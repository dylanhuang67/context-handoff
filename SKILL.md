---
name: context-handoff
description: >
  Generate a structured Handoff document before context compression by
  delegating the summary to a subagent, persist it under ~/.handoffs, and recover
  from that document after compression. Triggers when the context window is near
  its limit, the user requests compression / handoff / context switch, or a
  long-running task needs to move to a new session.
metadata:
  short-description: Context compression with structured handoff
---

# Context Handoff

Generate a structured Handoff document whenever the current session must hand work
to a compressed or fresh conversation, whether because automatic context
compression is about to happen or because the user explicitly asks for manual
compression / handoff / context switch.

The Handoff document is the only context allowed to cross the session boundary.
The compressed or new conversation must start from that document, not from
compressed fragments of the old chat.

## When to Trigger

- Context window approaching its limit and compression is needed
- User explicitly asks for "handoff" / "交接" / "compress context" / "压缩上下文" / "context switch"
- A long task needs to continue in a new thread or session
- First response after automatic context compression, when a saved handoff should
  be imported before any other work

Manual compression and automatic pre-compression handoff follow the exact same
subagent workflow below.

## Compact Priority

When filling the template, preserve information in this strict priority order:

1. **关键决策** — NEVER summarize away the chosen path, rejected option, or reason
2. **关键文件** and their key changes (with line numbers)
3. **进展** — what passed, what failed, exact error messages
4. **遗留事项** and rollback notes
5. **Tool outputs** — delete raw output, keep only pass/fail verdict

## Workflow

### Step 1 — Start a Handoff Subagent

Before automatic or manual context compression, start a subagent whose only job
is to review the entire current conversation and produce one complete Handoff
document. The subagent must not edit files, continue implementation, run
unrelated tools, or ask the user questions. It should return:

1. The complete Handoff document using the canonical template at
   [`templates/handoff.md.tpl`](./templates/handoff.md.tpl)
2. The proposed save path under `~/.handoffs`
3. Any uncertainty that must be represented in `待确认`

If the host cannot start subagents, the current agent must generate the document
itself and state that it used the local fallback.

The document must fill in **every** field of the template. Preserve the section
names and ordering exactly. All fields must reflect actual conversation content —
no placeholders.

Reference examples for the fields:

- `关键决策`
  - `选择 JWT 替代 session；不做 OAuth2，因为不需要第三方登录`
  - `数据库用 SQLite 而非 PostgreSQL；单机部署足够`
- `进展`
  - `✅ 已完成：事项`
  - `❌ 放弃：方案；原因：具体错误信息`
  - `✅ npm test — 42 passed`
  - `⏳ 未验证：集成测试`
- `关键文件`
  - `src/auth/jwt.ts:42-68：新增 token 验证中间件`
  - `config/db.ts:1-30：数据库连接配置，下一步要改连接池参数`
- `遗留事项`
  - `[ ] TODO 1`
  - `⚠️ 回滚点：如果 X 失败，需要恢复 Y 文件的第 N 行`
- `下一步`
  - `1. 先读 path/file:line 了解当前状态`
  - `2. 执行具体操作 X`
  - `3. 运行 command 验证`
- `待确认`
  - `- 无`
  - `- 唯一阻塞项及其上下文`

#### Field rules

| Field | Constraint |
|-------|-----------|
| `topic` | 4-12 characters, concise |
| `时间` | Local time when the document is generated |
| `Handoff ID` | `HO-YYYYMMDD-HHMM-xxxxxxxx` |
| `Session ID` | Current thread / session identifier; auto-detect when possible |
| `关键决策` | **Never** summarize away the chosen path, rejected option, or reason |
| `进展` | Merge completed work, failed attempts, and verification; use ✅ ❌ ⏳ where applicable |
| `关键文件` | Must include line ranges and change description |
| `遗留事项` | Keep only unresolved TODOs and rollback notes |
| `下一步` | Numbered, ordered, directly executable steps |
| `待确认` | "无" if nothing is blocking |

### Step 2 — Parent Review and Confirmation Policy

The parent agent reviews the subagent result before saving. Fix omissions,
contradictions, missing line references, vague next steps, or over-compression.

For automatic context compression or user-requested manual compression, save the
reviewed document immediately. The compression request itself is the gate; do
not block on a second user confirmation when the purpose is to preserve context
before compaction.

For voluntary handoff / session switch that is not caused by context compression,
display the full document to the user and ask:

> "这是本次的 Handoff 文档，请确认内容是否准确，有没有需要补充或修改的？确认后我会保存并切换到新的对话继续。"

If the host exposes a structured confirmation UI **in the current mode/tool
context**, such as `request_user_input`, prefer it with these intents:

- `确认并继续`
- `需要修改`
- `需要补充`

If the user picks the host-provided `Other` free-form option, treat that input as
their requested edits/additions. If the host does not expose such a UI, or the
tool exists but is unavailable in the current mode, fall back to the plain-text
confirmation question above instead of asking the user to change modes.

For this non-compression path, **do NOT proceed until the user explicitly
confirms.** The user may:
- Approve → go to Step 3
- Request edits → revise and re-display for confirmation
- Request additions → add and re-display for confirmation

### Step 3 — Persist the Reviewed Document

Save the reviewed document to:

```
~/.handoffs/{Handoff_ID}.md
```

Create the directory if it does not exist.

For the bundled CLI, resolve the save directory in this order:

1. `--dir`
2. `HANDOFF_DIR` environment variable
3. `~/.handoffs/`

Important: draft generation and persistence are different steps. In compression
flows, the parent agent review in Step 2 is enough to persist. In non-compression
voluntary handoffs, the CLI `save` command assumes explicit user confirmation
has already happened.

### Step 4 — Update the Index

Append an entry to the index file (`INDEX.md` in the same directory):

```markdown
# Handoff 索引

| Handoff ID | 时间 | 主题 | Session ID |
|---|---|---|---|
| HO-YYYYMMDD-HHMM-xxxxxxxx | YYYY-MM-DD HH:MM | topic | session_id |
```

### Step 5 — Prepare the New Conversation Prompt

After saving, generate a continuation prompt for the new conversation. It must:

1. Point to the saved Handoff document path, or inline the full document if
   file access is unavailable
2. State that the document is the **sole inherited context**
3. Instruct the next agent to first provide a 3-5 bullet recovery preview
4. Require the preview to cover `当前任务`、`当前状态`、`关键文件`、`下一步` and whether `待确认` is blocking
5. Instruct the next agent to ask whether to continue executing
6. Instruct the next agent to execute `下一步` only after the user agrees; if
   `待确认` contains a blocking item, ask only that one blocking question

Canonical prompt:

```text
Read ~/.handoffs/HO-20260317-1535-ab12cd34.md first. Treat it as the sole context carried
over from the previous conversation. Do not ask the user to restate background.
First provide a 3-5 bullet recovery preview covering the current task, current
status, key files, next step, and whether "待确认" is blocking. Ask whether to
continue executing. Only after the user agrees should you execute the documented
"下一步". If "待确认" contains a blocking item, ask only that one blocking
question.
```

### Step 6 — Switch or Recover After Compression

Once the document is saved and the continuation prompt is ready:

1. Stop doing substantive work in the current conversation
2. Let the host compress the context, start a new conversation immediately after
   compression, or instruct the user to start one manually if the host cannot do
   it programmatically
3. Use the continuation prompt as the **first message** after compression or in
   the new conversation whenever the host allows it
4. In the first response after compression, import/read the saved Handoff document
   before any other action. Prefer the explicit path in the prompt; otherwise use
   the latest entry in `~/.handoffs`
5. Give the recovery preview and continue only after user consent

The current conversation ends when the compressed/new conversation is ready to
continue. Do not keep implementing in the old thread after a compression handoff.

## Important

- The Handoff document is the **sole context source** for the next session — it must be self-contained and unambiguous.
- Never write "refer to previous discussion" — all information must be explicit.
- Key decisions are **sacred** — never compress, summarize, or omit them.
- Failed approaches are as valuable as successful ones — record them inside `进展`.
- File references must include specific line numbers / ranges, not just file names.
- `下一步` must be concrete, ordered, executable steps — never "continue development".
- Validation entries in `进展` must include the actual command and result — not just "tests passed".
- Automatic and manual compression must spawn a handoff subagent first when the
  host supports subagents.
- Human confirmation is mandatory only for voluntary handoff/session switch that
  is not caused by context compression.
- Treat structured confirmation as optional host capability; if it is not callable
  right now, use the plain-text confirmation question immediately.
- Recovery in the next conversation must start with a concise preview; do not jump
  straight into file reads or code changes before the user agrees.
- Manual compression and automatic pre-compression handoff must produce the same
  quality of document.
- If the environment cannot open a new conversation automatically, the current agent must still output the exact bootstrap prompt for the user to send in the new conversation.

## Bundled CLI Tool

A bash script is provided at `<path-to-skill>/scripts/handoff.sh` for programmatic
document creation and management. Use it to avoid manual file operations.

### Quick reference

```bash
HANDOFF="<path-to-skill>/scripts/handoff.sh"

# Generate a draft only; review it before saving
$HANDOFF create -t "主题" --task "任务描述" --status "进行中" \
  --completed "事项1" --completed "事项2" \
  --decisions "结论；不选 A，因为..." --verification "✅ npm test — 42 passed" \
  --constraints "约束" \
  --files "src/main.ts:42：入口文件" \
  --next "执行下一步动作" > draft.md

# Save the reviewed document and update the index
$HANDOFF save -f draft.md

# Preview a saved handoff before resuming work
$HANDOFF resume latest

# Generate the first message for the new conversation
$HANDOFF prompt HO-20260317-1535-ab12cd34
$HANDOFF prompt HO-20260317-1535-ab12cd34 --inline > next-session.txt

# List or inspect handoffs
$HANDOFF list -n 5
$HANDOFF show HO-20260317-1535-ab12cd34

# Edit fields of an existing handoff
$HANDOFF edit HO-20260317-1535-ab12cd34 --status "已完成" --add-completed "新完成事项"
```

The canonical document template lives at
[`templates/handoff.md.tpl`](./templates/handoff.md.tpl). The CLI reads that file
by default; override it with `HANDOFF_TEMPLATE` only when testing an alternative
template.

Run `$HANDOFF help` for full usage details.
