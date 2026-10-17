# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## Unreleased

- New: OpenClaw on an Amazon Lightsail instance with static IP, SSH-only firewall, daily snapshot and SSM parameters (`serverless/infrastructure`), deployed with Serverless Framework. Adapted from a Hermes Agent base; **not deployed yet**
- New: stages `dev`, `test` and `prod` (the `allowed-stages` safeguard rejects others), each meant for its own AWS account; instance size per stage in `custom.bundleIds`
- New: Amazon Bedrock with Claude Haiku as the only model provider: an IAM user limited to invoking that one model and its key in Secrets Manager (`iam.yml`, `secrets-manager.yml`); the model is declared in `openclaw.json` with Bedrock discovery off, so no list permissions are needed
- New: `app/` (Dockerfile over `ghcr.io/openclaw/openclaw` + compose with one `gateway` service on host network, bound to loopback) shipped as releases over SSH by `scripts/lightsail.sh` (`deploy`, `rollback`, `status`, `logs`, `chat`, `model`, `ssh`, `tunnel`, `token`, `ip`)
- New: `deploy` renders a `config set --batch-json` payload (gateway, Bedrock, skills dir, Telegram allowlist) and applies it in a one-off container before starting the gateway
- New: stable gateway token generated once on the instance (`/opt/openclaw/gateway.token`); `npm run token` prints it for the Control UI
- New: empty `app/skills/` ready for your skills (mounted read-only at `/opt/skills` and registered in `skills.load.extraDirs`), with the `SKILL.md` template in `app/skills/README.md`
- New: Telegram as the default channel, with `dmPolicy: allowlist` and a list of user IDs
- New: dev container, `CLAUDE.md` and `.claude/` (rules, `deploy-validator` and `openclaw-expert` agents, `validate-environment`, `understand-service` and `add-openclaw-skill` skills), `cspell.json`, `ws.code-workspace`
- New: `docs/architecture.drawio` (draw.io diagram: deploy flow, chat flow and Control UI over an SSH tunnel; the gateway uses OpenClaw's mascot from its repository, MIT) and `docs/openclaw.md` with a Mermaid version, the `npm run` commands and the Control UI setup
- Pending: first real deploy; verify the config batch, the Telegram token handling, read-only skills and the Control UI origin check (see "Open items" in `CLAUDE.md`)
