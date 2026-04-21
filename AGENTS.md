# Context Handoff for Codex CLI

Use the local `context-handoff` skill to preserve work across context
compression.

Skill root:

```bash
<context-handoff-skill-dir>
```

Use paths relative to that skill root:

```bash
SKILL_DIR="<context-handoff-skill-dir>"
HANDOFF="$SKILL_DIR/scripts/handoff.sh"
```

## Working With Handoffs

Before automatic context compression, or when the user asks to manually compress
context / hand off / switch sessions:

1. Read `$SKILL_DIR/SKILL.md` if its workflow is not already loaded.
2. Start a subagent to review the current conversation and create the full
   Handoff document. The subagent must not edit files or continue implementation.
3. Review the subagent output as the parent agent. Fix missing decisions, vague
   next steps, missing file line references, and unresolved uncertainty.
4. Save the reviewed document with the CLI. The default location is
   `~/.handoffs/{Handoff_ID}.md`, with `~/.handoffs/INDEX.md` updated.
5. Use the generated bootstrap prompt as the first message after compression or
   in the new conversation when the host allows it.

For voluntary handoff/session switch that is not caused by compression, show the
full draft to the user and wait for explicit confirmation before saving.

## After Compression

On the first response after context compression, import the Handoff document
before any other work.

Prefer the explicit path from the bootstrap prompt. If no path is provided but
the conversation indicates it just resumed after compression, use the latest
handoff:

```bash
"$HANDOFF" resume latest
```

Treat the imported Handoff document as the sole inherited context. First provide
a 3-5 bullet recovery preview covering `当前任务`, `当前状态`, `关键文件`,
`下一步`, and whether `待确认` is blocking. Ask whether to continue executing.
Only execute `下一步` after the user agrees.

Do not import stale handoffs for unrelated sessions. If it is not clear that the
current conversation is a post-compression recovery, continue normally.
