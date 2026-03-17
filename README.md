# Context Handoff

A skill for AI coding agents (Codex, Claude Code, Alma) that generates structured Handoff documents before context compression, ensuring seamless task continuation across sessions.

## What it does

When your context window is about to overflow, this skill:

1. **Generates** a structured Handoff document capturing: current task, progress, completed items, key decisions, constraints, critical files (with line numbers), and next steps
2. **Requires human confirmation** before proceeding — no silent compression
3. **Saves** the document to disk with a unique ID (`HO-YYYYMMDD-HHMM`)
4. **Maintains an index** of all handoffs for easy lookup
5. **Enables the next session** to pick up exactly where you left off

## Installation

### Codex

Copy the `context-handoff` folder into your Codex skills directory:

```bash
cp -r context-handoff ~/.codex/skills/
```

### Claude Code

Reference the skill in your project's `CLAUDE.md` or copy `SKILL.md` content into your instructions:

```bash
# Option 1: Symlink
ln -s /path/to/context-handoff/SKILL.md .claude/context-handoff.md

# Option 2: Copy
cp context-handoff/SKILL.md .claude/context-handoff.md
```

Then add to your `CLAUDE.md`:
```markdown
Read and follow .claude/context-handoff.md when context compression is needed.
```

### Alma

```bash
cp -r context-handoff ~/.config/alma/skills/
```

## Handoff Document Template

```markdown
# Handoff：{topic}

- 时间：{YYYY-MM-DD HH:MM}
- Handoff ID：{handoff_id}
- Session ID：{session_id}

## 当前任务
- {one-line task description}

## 当前状态
- {current phase / progress / blockers}

## 已完成
- {completed item 1}
- {completed item 2}

## 关键决策
- {conclusion only}

## 关键约束
- {must-not-violate constraints}

## 关键文件
- `path:line`：{why the next session should look here}

## 下一步
- {concrete next action}

## 待确认
- 无 / {blocking item}
```

## Storage

| Platform | Handoff path | Index path |
|----------|-------------|------------|
| Alma | `~/.config/alma/memory/handoffs/` | `~/.config/alma/memory/handoffs/INDEX.md` |
| Codex / Claude Code | `.handoffs/` (project root) | `.handoffs/INDEX.md` |

## License

MIT

## CLI Usage

The bundled script `scripts/handoff.sh` provides a full CLI for managing handoff documents.

```bash
# Create
./scripts/handoff.sh create -t "重构登录模块" \
  --task "重构用户认证流程" \
  --status "进行中" \
  --completed "移除旧 session 逻辑" \
  --completed "新增 JWT 中间件" \
  --decisions "使用 JWT 替代 session" \
  --files "src/auth/jwt.ts:42：核心验证逻辑" \
  --next "实现 refresh token 端点"

# List
./scripts/handoff.sh list -n 5

# Show
./scripts/handoff.sh show HO-20260317-1535

# Edit
./scripts/handoff.sh edit HO-20260317-1535 \
  --status "已完成" \
  --add-completed "refresh token 已实现"

# Save (from stdin or file, updates index)
cat confirmed.md | ./scripts/handoff.sh save
./scripts/handoff.sh save -f confirmed.md

# Help
./scripts/handoff.sh help
```
