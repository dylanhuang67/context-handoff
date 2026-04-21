# Context Handoff

A reusable skill for AI coding agents to prepare a structured handoff before
context compression or session switching, then continue after compression from
that handoff document.

## Use When

- The context window is getting tight
- Work needs to continue in a new session or thread
- You want an explicit, reviewable handoff instead of silent compression
- You want manual handoff and automatic pre-compression handoff to behave the same way

## What It Produces

- A handoff document at `~/.handoffs/HO-YYYYMMDD-HHMM-xxxxxxxx.md`
- An index at `~/.handoffs/INDEX.md`
- A self-contained task snapshot covering current task, status, decisions, progress, files, constraints, open items, next steps, and pending confirmations
- A standard bootstrap prompt for the next conversation

The workflow lives in [`SKILL.md`](./SKILL.md), and the canonical handoff document
template now lives in [`templates/handoff.md.tpl`](./templates/handoff.md.tpl).

## Install

1. Put the `context-handoff` folder somewhere your agent can read.
2. Reference [`SKILL.md`](./SKILL.md) from your agent's system prompt, workspace instructions, or skill registry.
3. Invoke the skill when a handoff or context compression is needed.

Example instruction:

```text
Read /path/to/context-handoff/SKILL.md and follow it whenever a handoff, context compression, or session switch is needed.
```

## Workflow

1. Before automatic or manual compression, start a subagent to generate the handoff document from the current conversation.
2. The parent agent reviews and fixes the subagent output.
3. Save the reviewed document under `~/.handoffs/`.
4. After compression, import/read the saved handoff before any other work.
5. Show a short recovery preview and continue only after the user agrees.

If the host cannot open a new conversation programmatically, the CLI still gives
you the exact first message that the compressed/new conversation should start with.

If the host cannot start subagents, the current agent should generate the handoff
itself and state that it used the fallback.

For voluntary handoff/session switch that is not caused by context compression,
show the full draft to the user and wait for explicit confirmation before
saving. If the host exposes a structured confirmation UI, you can present choices
such as `确认并继续`, `需要修改`, and `需要补充`; otherwise fall back to a
plain-text confirmation question.

The CLI does not collect confirmation on your behalf: `create` renders a draft,
and `save` should be called only after the parent agent has reviewed the draft.
For non-compression handoff, that review also requires explicit user
confirmation.

Resuming work is separate from saving a handoff. The generated prompt now tells
the next agent to read the saved document, give a 3-5 bullet recovery preview,
and ask whether to continue before executing `下一步`.

## CLI

The bundled script at `scripts/handoff.sh` can create drafts, save reviewed
handoffs, list them, show them, preview them for recovery, edit them, and
generate the first message for the next conversation.

```bash
# 1) Generate a draft only
./scripts/handoff.sh create -t "重构登录模块" \
  --task "重构用户认证流程" \
  --status "进行中" \
  --completed "移除旧 session 逻辑" \
  --verification "✅ npm test — 42 passed" \
  --files "src/auth/jwt.ts:42：核心验证逻辑" \
  --next "实现 refresh token 端点" > draft.md

# 2) Parent agent reviews draft.md, revises if needed, then saves it
./scripts/handoff.sh save -f draft.md

# 3) Preview the saved handoff before resuming work
./scripts/handoff.sh resume latest

# 4) Reuse the printed bootstrap prompt, or regenerate it later
./scripts/handoff.sh prompt HO-20260317-1535-ab12cd34
./scripts/handoff.sh prompt HO-20260317-1535-ab12cd34 --inline > next-session.txt

# Inspect or update
./scripts/handoff.sh list -n 5
./scripts/handoff.sh show HO-20260317-1535-ab12cd34
./scripts/handoff.sh edit HO-20260317-1535-ab12cd34 --add-completed "refresh token 已实现"
```

Defaults:

- Draft output: stdout
- Handoff path: `~/.handoffs/{Handoff_ID}.md`
- Index path: `~/.handoffs/INDEX.md`
- Handoff ID format: `HO-YYYYMMDD-HHMM-xxxxxxxx`
- Override directory: `--dir` or `HANDOFF_DIR`

Run `./scripts/handoff.sh help` for full usage.

The CLI reads the bundled template at `templates/handoff.md.tpl` by default. Set
`HANDOFF_TEMPLATE` only if you want to test a different template file.

## License

MIT
