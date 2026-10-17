# When there is an objective — openclaw-lightsail

Today the agent only answers questions. This says **where each thing goes** once there is a
concrete objective (for example "summarize my emails every morning"). Items marked ⚠️ come from
OpenClaw's documentation and were not tested here.

## Map: what the owner wants → what changes

| Wants…                                            | Change                                                                                  | Published with                                                  |
| ------------------------------------------------- | --------------------------------------------------------------------------------------- | --------------------------------------------------------------- |
| Teach it a procedure (skill)                      | `app/skills/<name>/SKILL.md` (+ `references/`, `scripts/`)                              | `npm run deploy-app:dev`                                        |
| A personality or fixed rules                      | files in the workspace on the server, `/opt/openclaw/data/workspace` (`npm run ssh`) ⚠️ | not in git                                                      |
| Choose the model                                  | `BEDROCK_MODEL_ID`: `deploy-infra` (IAM policy) then `deploy-app` (provider block)      | `npm run deploy-app:dev`                                        |
| System tools (git, jq, ffmpeg…)                   | `EXTRA_APT_PACKAGES` in `.envs/config.env`                                              | `npm run deploy-app:dev` (rebuilds the image)                   |
| A service API key                                 | new variable in `.envs/config.env` and `app/env.template`                               | `npm run deploy-app:dev`                                        |
| Another channel (Discord, Slack…)                 | the channel's variables, as above (with its allowlist)                                  | `npm run deploy-app:dev`                                        |
| Scheduled tasks                                   | asked in chat; OpenClaw has its own scheduler ⚠️                                        | `npm run chat`                                                  |
| More server capacity                              | `custom.bundleIds` in `serverless/infrastructure/serverless.yml`                        | `npm run deploy-infra:dev`                                      |
| A separate agent (other objective, other secrets) | another stage with its `config.<stage>.env` and `aws.<stage>.env`                       | `npm run deploy-infra:<stage>` and `npm run deploy-app:<stage>` |

## Recommended flow

1. Write the objective in one sentence, plus what the agent must be able to do and what it must never do.
2. **Create the skill** (the most important part: the agent follows instructions, not code): `add-openclaw-skill`, or `mkdir app/skills/<name>` and fill `SKILL.md` from the template in `app/skills/README.md`. `name` must equal the folder.
3. **Declare what it needs**: keys in `.envs/config.env` (+ `env.template`), packages in `EXTRA_APT_PACKAGES`. A new secret never goes in CloudFormation.
4. **Deploy** (the owner): `npm run deploy-app:dev`, then `npm run status` and `npm run logs`.
5. **Test** with `npm run chat` (or Telegram) asking for what the skill says. If it is not used, improve the `description`: it is the only thing read before deciding to load it.
6. **Record the change** in `changelog.md`.

## Repo skills vs. the agent's skills

- `app/skills/` → the ones the owner versions; shipped in every release, read-only in the container (`/opt/skills`).
- `/opt/openclaw/data/workspace/skills` → the ones OpenClaw writes itself or installs from its hub. They live in the server volume, covered by the daily snapshot but not by git. If one is good, copy it to `app/skills/`.
- `.claude/skills/` → Claude Code skills for working in this repo (not OpenClaw's).

## Before going beyond a PoC

- Keep `OPENCLAW_IMAGE_TAG` pinned to a version (not `latest`) and update it deliberately.
- Keep the channel allowlist; the agent has a terminal.
- Consider a separate `prod` stage and a manual snapshot before any `remove`.
