# Skills — openclaw-lightsail

Two different things are called "skills" here:

- **OpenClaw skills** (what the agent loads): `app/skills/<name>/SKILL.md`. This is the
  deliverable when there is an objective. See `objective.md`.
- **Claude Code skills** (what helps work in this repo): `.claude/skills/`.

## OpenClaw skill format

Folder `app/skills/<name>/` with `SKILL.md` (agentskills.io format, as OpenClaw uses):

```markdown
---
name: <same as the folder>
description: <one sentence: what it does and when to use it>
---

# Title / When to use / Steps / Notes / References
```

Optional `references/`, `templates/`, `scripts/`, `assets/`. The agent reads only the
`description` first and the whole file when it decides to use the skill, so the
description must carry the words a user would use. Keep `SKILL.md` short; long material
goes in `references/`. Start from the template in `app/skills/README.md`.

Every folder must have a `SKILL.md` whose `name` equals the folder (no automated check yet). Skills ship with `npm run deploy-app:dev` (mounted read-only at `/opt/skills`).

OpenClaw loads skills from several places, highest precedence first: `<workspace>/skills`,
`.agents/skills`, `~/.openclaw/skills`, bundled skills, and last `skills.load.extraDirs`. `deploy`
puts `/opt/skills` in `skills.load.extraDirs` (through `config set --batch-json`), so a skill of the
same name in the workspace wins. It finds `SKILL.md` up to 6 levels deep, and rescans about once a
minute (`skills.load.watch`) and on restart. Optional frontmatter: `user-invocable`,
`disable-model-invocation` and `metadata.openclaw` (gating with `requires.bins`, `requires.env`).

Not verified: the docs do not say whether a read-only extra directory works; after the first
`deploy-app` with a skill, check `npm run chat` (or `openclaw skills list` inside the container). Skills the
agent writes itself or installs live in the data volume; git is the source of truth only for `app/skills/`.
