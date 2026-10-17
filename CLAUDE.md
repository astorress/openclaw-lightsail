# openclaw-lightsail — OpenClaw on AWS Lightsail (generic deployment base)

## Repository context

`openclaw-lightsail` is a standalone project: it carries its own Docker setup, credentials
folder, docs and deploy tooling. It depends on nothing deployed by anyone else.

The goal today is **not a functionality**: it is to find out how to deploy and maintain
an agent built with [OpenClaw](https://docs.openclaw.ai/) on a Lightsail VPS, all from a Docker dev container and with Infrastructure as
Code. The agent only answers questions, through Telegram and `npm run chat`. When a real
objective appears, `.claude/rules/objective.md` says where each change goes (skills, model, keys,
channels).

Status: **adapted from a working Hermes Agent base, never deployed**. Everything about OpenClaw comes from its
documentation and has not been run: the first `deploy-app:dev` is the real test. What is open is under "Open items".

## Folder structure

```text
openclaw-lightsail/
├── .devcontainer.json, .docker/   # dev container (stage img-openclaw): tools to develop and deploy
├── .envs/                         # aws.env, sls.env, config.env (git-ignored)
├── app/                           # what is deployed to the instance
│   ├── Dockerfile                 # official ghcr.io/openclaw/openclaw image + EXTRA_APT_PACKAGES
│   ├── docker-compose.yml         # gateway (agent + Telegram + Control UI), no published ports
│   ├── env.template, env.sh       # variables that travel to the server (envsubst → app/.env)
│   └── skills/                    # OpenClaw skills we version; mounted read-only at /opt/skills
├── serverless/infrastructure/     # Serverless Framework v4 → CloudFormation (Lightsail)
│   ├── serverless.yml, lightsail.yml, ssm.yml, cfn-collisions.yml
│   ├── iam.yml, secrets-manager.yml  # Bedrock IAM user (invoke one model only) + its key
│   ├── user-data.sh               # instance bootstrap (Docker, swap, /opt/openclaw)
│   ├── allowed-cidrs.js           # ALLOWED_SSH_CIDR → firewall (empty = SSH open)
│   └── downloadSshKeyPair.sh      # default Lightsail key → ~/.ssh (deploy:finalize hook)
├── scripts/lightsail.sh           # deploy and day-2 operations over SSH
├── docs/                          # openclaw.md (Mermaid diagram, npm commands, Control UI; Spanish) + architecture.drawio
└── .claude/                       # rules, agent and skills for Claude Code
```

## Commands

Inside the dev container (`OpenClawAgent`, folder `/app`):

```bash
npm run format:check    # prettier (yml, md)
npm run spell           # cspell (en, es)
```

Deploy and operations are in `.claude/rules/deployment.md`.

## Conventions

- Stages are `dev`, `test`, `prod` (one AWS account per stage: names carry no stage).
  Per-stage differences: `custom.bundleIds` and the `config.env` / `aws.env` you copied for that stage. See
  `.claude/rules/environments.md`.
- **Claude never deploys** (`.claude/rules/deployment.md`).
- Secrets you write (the Telegram token) never enter CloudFormation or
  `user-data.sh`: they travel only in `app/.env` (0600), rendered at deploy time and deleted
  locally on exit. The one exception is generated, not written: the Bedrock IAM user's access key
  is created by the stack (`iam.yml`), stored in Secrets Manager (`secrets-manager.yml`) and
  read by `scripts/lightsail.sh deploy` as `BEDROCK_AWS_*`; never ship the deployer's `AWS_*`.
- Nothing publishes a port except SSH (22). It is open to any IP while `ALLOWED_SSH_CIDR` is empty (PoC decision,
  key-only); setting it restricts SSH to those CIDRs. Never publish another port.
- A channel with a bot token **requires** its allowlist (OpenClaw runs shell commands). Never
  use `dmPolicy: open`.
- Do not override `ENTRYPOINT`/`CMD` in `app/Dockerfile`: tini starts the base image's
  `docker-entrypoint.mjs`, which runs the gateway as `node` (uid 1000). The data folders on the host must belong to uid 1000.
- A new variable goes in `app/env.template` (if the agent needs it), in `.envs/config.env` and
  in the README glossary.
- Document every change in `changelog.md`. Markdown is formatted with prettier;
  user-facing docs are in Spanish, code and rules in English.
- Anything taken from the OpenClaw documentation and not run here is marked "not verified".

## `.claude/`

- `rules/`: `architecture.md`, `dependencies.md`, `deployment.md`, `environments.md`, `integrations.md`, `skills.md`.
- `agents/openclaw-expert`: expert on this project; `agents/deploy-validator`: checks readiness and returns the commands, never deploys.
- `skills/understand-service`: onboarding; `skills/validate-environment`: quick pre-deploy check; `skills/add-openclaw-skill`: create or change an OpenClaw skill in `app/skills/`.

## Local development

Open the folder in VS Code and _Reopen in Container_ (`.devcontainer.json`): it builds
`.docker/Dockerfile` (stage `img-openclaw`) as `OpenClawAgent`, mounts the project at `/app` and
`~/.ssh-openclaw` at `/home/openclaw/.ssh`, and `.docker/entrypoint.sh` configures git, runs
`npm install` and writes the AWS credentials. Outside VS Code:

```bash
docker compose -f .docker/docker-compose.yml up -d
docker exec -it OpenClawAgent bash
```

## Environment variables

`.envs/aws.env` and `.envs/sls.env` hold the credentials (`AWS_ACCESS_KEY_ID`,
`AWS_SECRET_ACCESS_KEY`, `AWS_DEFAULT_REGION`, `AWS_DEFAULT_OUTPUT`, `SERVERLESS_ACCESS_KEY`);
`.envs/config.env` and `aws.env` are the only ones read: to change stage, copy
`config.<stage>.env` / `aws.<stage>.env` over them and rebuild the container (no overlay, so
variables of two stages never mix). All are git-ignored. The full list, with what each one does, is in
`.claude/rules/environments.md` and the README glossary.

## Deployment

`npm run deploy-infra:<stage>` creates the Lightsail stack and `npm run deploy-app:<stage>`
ships a release of `app/`; `npm run remove-infra:<stage>` removes the stack. Order, gotchas and
what Claude may and may not run: `.claude/rules/deployment.md`.

## Open items

- **Never deployed**: nothing here has been run. Expect to fix the `config set --batch-json` block in `scripts/lightsail.sh` (key names, object values) and the first-run `onboard` step on the first deploy.
- **Image tag**: `OPENCLAW_IMAGE_TAG` defaults to the pinned `2026.9.3` (the tag exists in GHCR); check for a newer release before using it for real (OpenClaw has had a remote-code-execution CVE) and never use `latest`.
- **Telegram token**: `deploy` relies on `TELEGRAM_BOT_TOKEN` in `app/.env` (OpenClaw's Docker docs say so); if it is ignored, put `channels.telegram.botToken` in the batch.
- **Skills**: a read-only `/opt/skills` registered in `skills.load.extraDirs` is not confirmed; check `npm run chat` after the first skill.
- **Control UI**: reached through `npm run tunnel` (or an SSH `-L 18789`) with `npm run token`; the origin check (`gateway.controlUi.allowedOrigins`) is not confirmed.
- `test` and `prod`: never deployed.
- `docs/architecture.drawio` is the draw.io diagram (page `OpenClaw`; adapted from the Hermes one, exported and checked visually; the gateway icon is OpenClaw's mascot, `ui/public/favicon.svg` from github.com/openclaw/openclaw (MIT, OpenClaw Foundation) without its SMIL animation. `docs/openclaw.md` holds the user-facing guide: a Mermaid version of the same flow, `npm run` commands and the Control UI. When the architecture changes, update the diagram, `docs/openclaw.md` and `.claude/rules/architecture.md` together.

## Commit convention

One-line subject, imperative, no trailing period, followed by a body with one `- ` bullet per
distinct change. Empty folders that must exist are kept with a `.gitignore`, never `.gitkeep`.
One commit per distinct change. Claude only commits when the owner asks, and never pushes.

See `.claude/rules/` for detailed operational context.
