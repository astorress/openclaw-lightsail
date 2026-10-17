# Architecture — openclaw-lightsail

Diagram: `docs/architecture.drawio` (page `OpenClaw`; the same flow as a Mermaid chart is in `docs/openclaw.md`). What matters when editing:

- **Two containers, two purposes**: the dev container (`.docker/`, image stage
  `img-openclaw`) is where everything runs; `app/` is what runs on the instance.
- **One node**: Lightsail Ubuntu 24.04 + static IP + firewall (22 only) + daily snapshot.
  State lives in `/opt/openclaw/data` (mounted at `/home/node/.openclaw`: `openclaw.json`,
  workspace, sessions, memory, skills the agent creates) and `/opt/openclaw/auth` (mounted at
  `/home/node/.config/openclaw`). Both belong to uid 1000 (`node`, created by `user-data.sh`).
  No HA; the snapshot is the safety net.
- **`gateway`** (`node openclaw.mjs gateway --port 18789`): runs the agent, Telegram and the Control UI on
  one port. `network_mode: host` and `gateway.bind=loopback` keep it on `127.0.0.1:18789`, reached by
  SSH tunnel with the gateway token (`npm run token`). It publishes no ports. Never set
  `gateway.bind` to `lan` or open 18789 in `lightsail.yml`.
- **Releases**: `/opt/openclaw/releases/<timestamp>/` (last 3 kept), `current` symlink,
  `docker compose up -d` from the release folder.
- **Gateway token**: `/opt/openclaw/gateway.token` (0600), created once per instance by `deploy` and
  shipped as `OPENCLAW_GATEWAY_TOKEN` in `app/.env`. It does not change between releases.
- **Config as code**: `deploy` renders `config.batch.json` (gateway, Bedrock provider and model, skills dir,
  Telegram policy) and applies it with `openclaw config set --batch-json` in a one-off container
  **before** starting the gateway. `openclaw.json` itself lives in the data volume, not in git.
- **Skills**: `app/skills/` ships in each release and is mounted read-only at `/opt/skills`; the batch
  registers it in `skills.load.extraDirs` (lowest precedence). Skills the agent writes or installs live in
  the data volume (`workspace/skills`).
- **SSM** (`/openclaw/LightsailPublicIp`, `LightsailInstanceName`) is how `scripts/lightsail.sh` finds
  the server without storing IPs.
- Another agent = another stage (another AWS account) or another OpenClaw agent/profile on the same instance.

## Dev container vs. agent container

|         | Dev container                                                     | Agent container                                          |
| ------- | ----------------------------------------------------------------- | -------------------------------------------------------- |
| Folder  | `.docker/` (+ `.devcontainer.json`)                               | `app/`                                                   |
| Purpose | Develop and deploy (AWS CLI, Serverless, cfn-lint, SSH, envsubst) | What runs on Lightsail: OpenClaw                         |
| Image   | `node:24` + Python 3.13 (stage `img-openclaw`)                    | `ghcr.io/openclaw/openclaw:<tag>` + `EXTRA_APT_PACKAGES` |
| Secrets | `.envs/aws.env`, `sls.env`, `config.env` (environment variables)  | `app/.env` rendered on every deploy (0600)               |

## Pieces

- **Instance**: Ubuntu 24.04, size from `custom.bundleIds`, daily snapshot; uses the region's default key pair (`downloadSshKeyPair.sh` downloads it after each deploy). OpenClaw needs RAM: keep at least 2 GB (`small_3_0`); the AWS blueprint recommends 4 GB.
- **Firewall** (`Networking.Ports`): TCP 22 only, from `ALLOWED_SSH_CIDR`; empty = any IPv4, key only.
- **User data** (once): Docker CE + compose, log limits, 2 GB swap, `/opt/openclaw` and the data folders.
- **Static IP**: fixed address for SSH and the Control UI tunnel.

## What `deploy-app` does (`scripts/lightsail.sh deploy`)

1. `app/env.sh` renders `app/env.template` → `app/.env` from `config.env` (empty values dropped).
2. Reads the agent's IAM key (Bedrock) from Secrets Manager and validates: credentials exist and, with a Telegram token, `TELEGRAM_ALLOWED_USERS`.
3. Reads or creates the gateway token on the instance and appends it to `app/.env`; renders `app/config.batch.json` with `jq`.
4. `tar` of `app/` over SSH to `/opt/openclaw/releases/<timestamp>/`.
5. `docker compose build`, then a one-off `docker compose run` that runs `onboard --mode local --no-install-daemon` (only if there is no `openclaw.json`) and applies the batch; then `docker compose up -d`, `current` points to the release and 3 releases are kept.
6. Checks the container is `running` and `/healthz` answers on loopback, otherwise shows the logs. `npm run rollback` starts the previous release.
7. The local `app/.env` and `app/config.batch.json` are deleted on exit.

## Why it is built this way

- **Instance + Docker, not Lightsail Container Service**: the agent needs persistent state (memory, sessions) and the container service has no volumes.
- **Instance + Docker, not the AWS OpenClaw blueprint**: the blueprint is a prebuilt image configured by hand; this keeps releases, pinned versions, rollback and the IAM user limited to one model in code.
- **Nothing published**: Telegram is outbound and the Control UI is loopback. OpenClaw has had remote-code-execution CVEs and many exposed instances: pin `OPENCLAW_IMAGE_TAG` and keep the gateway private.
- **Secrets you write stay outside CloudFormation**: user data and the template are readable. The only secret CloudFormation handles is the Bedrock access key it creates itself (`iam.yml` → `secrets-manager.yml`).
- **Bedrock discovery off, model declared**: `deploy` writes the provider and the single model, so the IAM user only needs `InvokeModel*` on that model (no `List*` permissions).
- **Mandatory allowlist**: the agent has tools and a shell; Telegram uses `dmPolicy: allowlist`, never `open`.
- **Image built on the server**: the extra layer is small; at larger scale publish it to ECR.

## Growing

Another channel (Discord, Slack, WhatsApp) = its settings in the `config.batch.json` block of `lightsail.sh` plus its token in `app/env.template`; the infrastructure does not change. More agents = another stage (own size in `custom.bundleIds`, own `config.<stage>.env` and `aws.<stage>.env`). For a concrete objective, see `objective.md`.
