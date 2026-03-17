# Context Handoff

A reusable skill for AI coding agents to create a structured handoff before context compression or session switching.

## Use When

- The context window is getting tight
- Work needs to continue in a new session or thread
- You want an explicit, reviewable handoff instead of silent compression

## What It Produces

- A confirmed handoff document at `.handoffs/HO-YYYYMMDD-HHMM.md`
- An index at `.handoffs/INDEX.md`
- A self-contained task snapshot covering current task, status, decisions, progress, files, constraints, open items, next steps, and pending confirmations

The full workflow and template live in [`SKILL.md`](./SKILL.md).

## Install

1. Put the `context-handoff` folder somewhere your agent can read.
2. Reference [`SKILL.md`](./SKILL.md) from your agent's system prompt, workspace instructions, or skill registry.
3. Invoke the skill when a handoff or context compression is needed.

Example instruction:

```text
Read /path/to/context-handoff/SKILL.md and follow it when a handoff or context compression is needed.
```

## CLI

The bundled script at `scripts/handoff.sh` can create, save, list, show, and edit handoff documents.

```bash
# Create
./scripts/handoff.sh create -t "重构登录模块" \
  --task "重构用户认证流程" \
  --status "进行中" \
  --completed "移除旧 session 逻辑" \
  --verification "✅ npm test — 42 passed" \
  --files "src/auth/jwt.ts:42：核心验证逻辑" \
  --next "实现 refresh token 端点"

# Save confirmed content and update index
cat confirmed.md | ./scripts/handoff.sh save

# Inspect or update
./scripts/handoff.sh list -n 5
./scripts/handoff.sh show HO-20260317-1535
./scripts/handoff.sh edit HO-20260317-1535 --add-completed "refresh token 已实现"
```

Defaults:

- Handoff path: `.handoffs/{Handoff_ID}.md`
- Index path: `.handoffs/INDEX.md`
- Override directory: `--dir` or `HANDOFF_DIR`

Run `./scripts/handoff.sh help` for full usage.

## License

MIT
