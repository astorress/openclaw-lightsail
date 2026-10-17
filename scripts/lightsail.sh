#!/bin/bash
set -euo pipefail

COLOR_RED=$(tput setaf 1)
COLOR_GREEN=$(tput setaf 2)
COLOR_BLUE=$(tput setaf 4)
COLOR_MAGENTA=$(tput setaf 5)
COLOR_DEFAULT=$(tput sgr0)

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REGION="${AWS_DEFAULT_REGION:-us-east-1}"
SERVICE_PREFIX="openclaw"
KEY_FILE=~/.ssh/openclaw.lightsail.$REGION.pem
REMOTE_DIR=/opt/openclaw
GATEWAY_PORT=18789
SSH_OPTS=(-i "$KEY_FILE" -o StrictHostKeyChecking=accept-new -o LogLevel=ERROR)

step() { echo "${COLOR_MAGENTA}$1/$2:${COLOR_GREEN} $3${COLOR_DEFAULT}"; }
fail() { echo "${COLOR_RED}$1${COLOR_DEFAULT}" >&2; exit 1; }

ensure_key() {
  [ -f "$KEY_FILE" ] || REGION=$REGION bash "$ROOT/serverless/infrastructure/downloadSshKeyPair.sh"
}
public_ip() {
  aws ssm get-parameter --name "/$SERVICE_PREFIX/LightsailPublicIp" \
    --query 'Parameter.Value' --output text ||
    fail "Stack not found: deploy it first (npm run deploy-infra:dev)."
}
target() { ensure_key; echo "ubuntu@$(public_ip)"; }
openclaw() { echo "docker exec ${1:-} openclaw node openclaw.mjs"; }

cmd="${1:-}"
case "$cmd" in
  key)
    REGION=$REGION bash "$ROOT/serverless/infrastructure/downloadSshKeyPair.sh"
    ;;
  ip)
    public_ip
    ;;
  myip)
    echo "$(curl -fsS https://checkip.amazonaws.com | tr -d '[:space:]')/32"
    ;;
  deploy)
    STEPS=5
    step 1 $STEPS "Rendering ${COLOR_BLUE}app/.env${COLOR_GREEN} from app/env.template."
    # BEDROCK_AWS_* keeps the deployer's AWS_* from reaching the server.
    creds="$(aws secretsmanager get-secret-value --secret-id "/$SERVICE_PREFIX/BedrockCredentials" \
      --query SecretString --output text)" ||
      fail "Bedrock credentials not found: deploy the stack first (npm run deploy-infra:<stage>)."
    export BEDROCK_AWS_ACCESS_KEY_ID="$(jq -r .access_key_id <<< "$creds")"
    export BEDROCK_AWS_SECRET_ACCESS_KEY="$(jq -r .secret_access_key <<< "$creds")"
    export BEDROCK_AWS_REGION="$(jq -r .region <<< "$creds")"
    MODEL="${BEDROCK_MODEL_ID:-us.anthropic.claude-haiku-5-5}"
    bash "$ROOT/app/env.sh"
    trap 'rm -f "$ROOT/app/.env" "$ROOT/app/config.batch.json"' EXIT
    grep -q '^AWS_ACCESS_KEY_ID=' "$ROOT/app/.env" || fail "The Bedrock secret has no access key."
    if [ -n "${TELEGRAM_BOT_TOKEN:-}" ] && [ -z "${TELEGRAM_ALLOWED_USERS:-}" ]; then
      fail "TELEGRAM_ALLOWED_USERS is required with a bot token: the agent has shell access."
    fi

    step 2 $STEPS "Checking the instance and the gateway token."
    host="$(target)"
    ssh "${SSH_OPTS[@]}" "$host" "test -f $REMOTE_DIR/.bootstrapped" ||
      fail "The instance is still bootstrapping (cloud-init). Retry in a few minutes."
    # One stable token per instance: it stays the same across releases (npm run token).
    token="$(ssh "${SSH_OPTS[@]}" "$host" "f=$REMOTE_DIR/gateway.token; [ -s \$f ] || (umask 077; openssl rand -hex 32 > \$f); cat \$f")"
    [ -n "$token" ] || fail "Could not read or create the gateway token."
    echo "OPENCLAW_GATEWAY_TOKEN=$token" >> "$ROOT/app/.env"

    # Settings applied with `config set --batch-json` before the gateway starts. Bedrock models are
    # declared explicitly (discovery off), so the IAM user only needs to invoke that one model.
    jq -n --arg model "$MODEL" --arg region "$BEDROCK_AWS_REGION" \
      --arg tg "${TELEGRAM_BOT_TOKEN:-}" --arg users "${TELEGRAM_ALLOWED_USERS:-}" '
      [
        {path: "gateway.mode", value: "local"},
        {path: "gateway.bind", value: "loopback"},
        {path: "gateway.controlUi.allowedOrigins", value: ["http://localhost:18789", "http://127.0.0.1:18789"]},
        {path: "plugins.entries.amazon-bedrock.config.discovery.enabled", value: false},
        {path: "models.providers.amazon-bedrock", value: {
          baseUrl: ("https://bedrock-runtime." + $region + ".amazonaws.com"),
          api: "bedrock-converse-stream",
          auth: "aws-sdk",
          models: [{id: $model, name: $model, reasoning: false, input: ["text", "image"],
                    cost: {input: 0, output: 0, cacheRead: 0, cacheWrite: 0},
                    contextWindow: 200000, maxTokens: 8192}]}},
        {path: "agents.defaults.model.primary", value: ("amazon-bedrock/" + $model)},
        {path: "skills.load.extraDirs", value: ["/opt/skills"]}
      ] + (if $tg != "" then [
        {path: "channels.telegram.enabled", value: true},
        {path: "channels.telegram.dmPolicy", value: "allowlist"},
        {path: "channels.telegram.allowFrom", value: ($users | split(",") | map(gsub("\\s"; "")) | map(select(length > 0)))}
      ] else [] end)' > "$ROOT/app/config.batch.json"

    release="$(date -u +%Y%m%d%H%M%S)"
    step 3 $STEPS "Uploading release ${COLOR_BLUE}$release${COLOR_GREEN}."
    COPYFILE_DISABLE=1 tar -C "$ROOT/app" --exclude=env.sh --exclude=env.template \
      --exclude=.gitignore -czf - . |
      ssh "${SSH_OPTS[@]}" "$host" "mkdir -p $REMOTE_DIR/releases/$release && tar -xzf - -C $REMOTE_DIR/releases/$release && chmod 600 $REMOTE_DIR/releases/$release/.env $REMOTE_DIR/releases/$release/config.batch.json"

    step 4 $STEPS "Building, configuring and starting the gateway."
    # One-off container: first-run onboarding (only if there is no config yet), then the settings.
    ssh "${SSH_OPTS[@]}" "$host" "cd $REMOTE_DIR/releases/$release && docker compose build && docker compose run -T --rm --no-deps --entrypoint sh gateway -c 'test -f /home/node/.openclaw/openclaw.json || node openclaw.mjs onboard --mode local --no-install-daemon; node openclaw.mjs config set --batch-json \"\$(cat)\"' < config.batch.json" ||
      fail "Could not configure OpenClaw (see the output above). Nothing was started."
    ssh "${SSH_OPTS[@]}" "$host" "cd $REMOTE_DIR/releases/$release && rm -f config.batch.json && docker compose up -d && ln -sfn $REMOTE_DIR/releases/$release $REMOTE_DIR/current && ls -1dt $REMOTE_DIR/releases/* | tail -n +4 | xargs -r rm -rf"

    step 5 $STEPS "Checking the gateway."
    sleep 15
    ssh "${SSH_OPTS[@]}" "$host" "docker inspect -f '{{.State.Status}}' openclaw | grep -qx running && curl -fsS http://127.0.0.1:$GATEWAY_PORT/healthz >/dev/null" ||
      { ssh "${SSH_OPTS[@]}" "$host" "docker logs --tail 50 openclaw" || true; fail "The gateway is not healthy. Fix it and deploy again, or: npm run rollback"; }
    echo "${COLOR_GREEN}Deployed release $release.${COLOR_DEFAULT}"
    ;;
  rollback)
    host="$(target)"
    ssh "${SSH_OPTS[@]}" "$host" "set -e; prev=\$(ls -1dt $REMOTE_DIR/releases/* | sed -n 2p); [ -n \"\$prev\" ] || { echo 'No previous release.'; exit 1; }; cd \$prev && docker compose up -d --build && ln -sfn \$prev $REMOTE_DIR/current && echo \"Rolled back to \$prev\""
    ;;
  releases)
    ssh "${SSH_OPTS[@]}" "$(target)" "ls -1dt $REMOTE_DIR/releases/*; echo current: \$(readlink $REMOTE_DIR/current)"
    ;;
  status)
    ssh "${SSH_OPTS[@]}" "$(target)" "cd $REMOTE_DIR/current && docker compose ps && $(openclaw) gateway status || true"
    ;;
  logs)
    exec ssh "${SSH_OPTS[@]}" "$(target)" "cd $REMOTE_DIR/current && docker compose logs -f --tail 100 gateway"
    ;;
  chat)
    exec ssh "${SSH_OPTS[@]}" -t "$(target)" "$(openclaw -it) tui"
    ;;
  model)
    # No argument: list the models. With an id: set it as default (it must be declared: only BEDROCK_MODEL_ID is).
    if [ -n "${2:-}" ]; then
      exec ssh "${SSH_OPTS[@]}" "$(target)" "$(openclaw) models set 'amazon-bedrock/$2'"
    fi
    exec ssh "${SSH_OPTS[@]}" "$(target)" "$(openclaw) models list"
    ;;
  ssh)
    exec ssh "${SSH_OPTS[@]}" "$(target)"
    ;;
  tunnel)
    echo "Control UI on http://localhost:$GATEWAY_PORT (Ctrl-C to close); paste the token from: npm run token"
    echo "From the dev container, forward that port in VS Code (Ports tab) to use it on your Mac."
    exec ssh "${SSH_OPTS[@]}" -N -L "$GATEWAY_PORT:127.0.0.1:$GATEWAY_PORT" "$(target)"
    ;;
  token)
    # The Control UI asks for the gateway token; it is the same across releases.
    ssh "${SSH_OPTS[@]}" "$(target)" "cat $REMOTE_DIR/gateway.token" | grep . ||
      fail "Gateway token not found: deploy the app first (npm run deploy-app:dev)."
    ;;
  *)
    echo "usage: $0 deploy|rollback|releases|status|logs|chat|model|ssh|tunnel|token|ip|key|myip" >&2
    exit 2
    ;;
esac
