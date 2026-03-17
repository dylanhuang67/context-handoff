---
name: context-handoff
description: >
  Generate a structured Handoff document before context compression to ensure
  seamless task continuation across sessions. Requires explicit human confirmation
  before compression. Triggers when the context window is near its limit, the user
  requests a handoff / context switch, or a long-running task needs to move to a
  new session.
metadata:
  short-description: Context compression with structured handoff
---

# Context Handoff

Generate a structured Handoff document when the context window is about to overflow,
then persist it so the next session can pick up exactly where this one left off.

The next agent instance should be able to read **only** this document and continue
the task without any other context. It replaces — not supplements — the compressed
conversation history.

## When to Trigger

- Context window approaching its limit and compression is needed
- User explicitly asks for "handoff" / "交接" / "compress context" / "context switch"
- A long task needs to continue in a new thread or session

## Compact Priority

When filling the template, preserve information in this strict priority order:

1. **Architecture decisions** — NEVER summarize, keep verbatim conclusions
2. **Modified files** and their key changes (with line numbers)
3. **Verification status** — what passed, what failed, exact error messages
4. **Open TODOs** and rollback notes
5. **Tool outputs** — delete raw output, keep only pass/fail verdict

## Workflow

### Step 1 — Generate the Handoff Document

Review the entire current conversation and fill in **every** field of the template
below. All fields must reflect actual conversation content — no placeholders.

```markdown
# Handoff：{topic}

- 时间：{YYYY-MM-DD HH:MM}
- Handoff ID：{handoff_id}
- Session ID：{session_id}

## 当前任务
{一句话描述当前正在做什么，≤30 字}

## 当前状态
{当前阶段 / 进度百分比 / 是否被阻塞}

## 架构决策（不可压缩）
{本会话中做出的所有架构 / 技术选型决策，只写结论}
{每条独立一行，写清楚"选了什么"以及"排除了什么"}
- 例：选择 JWT 替代 session；排除 OAuth2 因为不需要第三方登录
- 例：数据库用 SQLite 而非 PostgreSQL；单机部署足够

## 已完成
{已完成的事项，每项一行}
- ✅ 事项（通过验证）
- ✅ 事项（通过验证）

## 尝试过但失败的方案
{走过的弯路，避免下一个 agent 重蹈覆辙}
- ❌ 方案：失败原因（具体错误信息）
- ❌ 方案：失败原因
{如果没有失败方案，写"无"}

## 验证状态
{当前所有验证项的通过/失败状态}
- ✅ `npm test` — 42 passed
- ❌ `npm run lint` — 3 errors in src/auth.ts (unused import, missing type)
- ⏳ 未验证：集成测试
{如果没有验证项，写"无"}

## 关键文件变更
{本会话修改过或需要下一会话优先查看的文件}
{必须带行号，写清楚改了什么或为什么要看}
- `src/auth/jwt.ts:42-68`：新增 token 验证中间件
- `src/routes/login.ts:15`：改用新的 auth handler
- `config/db.ts:1-30`：数据库连接配置，下一步要改连接池参数

## 关键约束
{不能违反的技术限制、用户要求、项目规范}
- 约束 1
- 约束 2
{如果没有，写"无"}

## 待办 & 回滚注意
{未完成的 TODO，以及如果出错需要回滚的点}
- [ ] TODO 1
- [ ] TODO 2
- ⚠️ 回滚点：如果 X 失败，需要恢复 Y 文件的第 N 行
{如果没有，写"无"}

## 下一步（按顺序执行）
{下一个 agent 拿到此文档后应该立即按顺序执行的动作}
{必须是具体、可执行的步骤，不能是"继续开发"这种模糊描述}
1. 先读 `path/file:line` 了解当前状态
2. 执行具体操作 X
3. 运行 `command` 验证

## 待确认
{需要用户确认才能继续的阻塞项}
- 无 / {唯一阻塞项及其上下文}
```

#### Field rules

| Field | Constraint |
|-------|-----------|
| `topic` | 5-10 characters, concise |
| `时间` | Local time when the document is generated |
| `Handoff ID` | `HO-YYYYMMDD-HHMM` |
| `Session ID` | Current thread / session identifier |
| `架构决策` | **Never** summarize — keep full conclusions with what was chosen AND rejected |
| `尝试过但失败的方案` | Include exact error messages where possible |
| `验证状态` | Use ✅ ❌ ⏳ emoji prefix; include command and result count |
| `关键文件变更` | Must include line ranges and change description |
| `下一步` | Numbered, ordered, directly executable steps |
| `待确认` | "无" if nothing is blocking |

### Step 2 — Human Confirmation (mandatory)

After generating the document, **display the full document to the user** and ask:

> "这是本次的 Handoff 文档，请确认内容是否准确，有没有需要补充或修改的？确认后我会保存并执行压缩。"

**Do NOT proceed until the user explicitly confirms.** The user may:
- Approve → go to Step 3
- Request edits → revise and re-display for confirmation
- Request additions → add and re-display for confirmation

This step **cannot be skipped** under any circumstances.

### Step 3 — Persist the Document

Save the confirmed document to:

```
~/.config/alma/memory/handoffs/{Handoff_ID}.md
```

For Codex / Claude Code without Alma, save to:

```
.handoffs/{Handoff_ID}.md
```

Create the directory if it does not exist.

### Step 4 — Update the Index

Append an entry to the index file (`INDEX.md` in the same directory):

```markdown
# Handoff Index

| Handoff ID | Time | Topic | Session ID |
|---|---|---|---|
| HO-YYYYMMDD-HHMM | YYYY-MM-DD HH:MM | topic | session_id |
```

### Step 5 — Hand off to the Next Session

After saving, the next session (new agent / new thread / post-compression) must:
1. Read the saved Handoff document **first**, before anything else
2. Execute the "下一步" steps **in order**
3. **Never** re-ask "what do you want to do?"

If starting a new session manually, send the path of the Handoff document as the
first message:
```
Read .handoffs/HO-20260317-1535.md and continue from where it left off.
```

## Important

- The Handoff document is the **sole context source** for the next session — it must be self-contained and unambiguous.
- Never write "refer to previous discussion" — all information must be explicit.
- Architecture decisions are **sacred** — never compress, summarize, or omit them.
- Failed approaches are as valuable as successful ones — always document dead ends.
- File references must include specific line numbers / ranges, not just file names.
- "下一步" must be concrete, ordered, executable steps — never "continue development".
- Verification status must include the actual command and result — not just "tests passed".
- The human confirmation step is **non-negotiable**, even if the user previously said "just compress".

## Bundled CLI Tool

A bash script is provided at `<path-to-skill>/scripts/handoff.sh` for programmatic
document creation and management. Use it to avoid manual file operations.

### Quick reference

```bash
HANDOFF="<path-to-skill>/scripts/handoff.sh"

# Create a new handoff document
$HANDOFF create -t "主题" --task "任务描述" --status "进行中" \
  --completed "事项1" --completed "事项2" \
  --decisions "结论" --constraints "约束" \
  --files "src/main.ts:42：入口文件" \
  --next "执行下一步动作" --pending "无"

# Save a confirmed document and update index
cat draft.md | $HANDOFF save --dir .handoffs
$HANDOFF save -f draft.md --dir .handoffs

# List recent handoffs
$HANDOFF list -n 5

# Show a specific handoff
$HANDOFF show HO-20260317-1535

# Edit fields of an existing handoff
$HANDOFF edit HO-20260317-1535 --status "已完成" --add-completed "新完成事项"
```

Run `$HANDOFF help` for full usage details.
