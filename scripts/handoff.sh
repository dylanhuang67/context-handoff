#!/usr/bin/env bash
set -euo pipefail

VERSION="1.6.0"

default_dir() {
  if [[ -z "${HOME:-}" ]]; then
    echo "错误：HOME 未设置，无法解析默认 ~/.handoffs；请设置 HANDOFF_DIR 或使用 --dir" >&2
    exit 1
  fi
  printf '%s\n' "$HOME/.handoffs"
}

: "${HANDOFF_DIR:=}"
: "${HANDOFF_TEMPLATE:=}"

now_ts() { date "+%Y-%m-%d %H:%M"; }

random_hex() {
  if command -v xxd >/dev/null 2>&1; then
    head -c 4 /dev/urandom | xxd -p
  else
    od -An -N4 -tx1 /dev/urandom | tr -d ' \n'
  fi
}

now_id() { printf '%s-%s\n' "$(date "+%Y%m%d-%H%M")" "$(random_hex)"; }

script_dir() {
  cd "$(dirname "${BASH_SOURCE[0]}")" && pwd
}

skill_dir() {
  cd "$(script_dir)/.." && pwd
}

latest_project_session() {
  local project_path="$1"
  local files=()

  [[ -d "$project_path" ]] || return 0

  shopt -s nullglob
  files=("$project_path"/*.jsonl)
  shopt -u nullglob

  [[ ${#files[@]} -gt 0 ]] || return 0
  ls -t "${files[@]}" 2>/dev/null | head -n 1 || true
}

autodetect_session_id() {
  if [[ -n "${SESSION_ID:-}" ]]; then
    printf '%s\n' "$SESSION_ID"
    return
  fi

  if [[ -n "${CODEX_THREAD_ID:-}" ]]; then
    printf '%s\n' "$CODEX_THREAD_ID"
    return
  fi

  if [[ -n "${CODEX_TUI_SESSION_LOG_PATH:-}" ]]; then
    basename "$CODEX_TUI_SESSION_LOG_PATH" .jsonl
    return
  fi

  if [[ -n "${CLAUDE_SESSION_ID:-}" ]]; then
    printf '%s\n' "$CLAUDE_SESSION_ID"
    return
  fi

  local cwd project_dir session_file
  cwd="$(pwd)"
  project_dir="$(printf '%s' "$cwd" | sed 's|^/|-|' | tr '/._' '---')"

  session_file="$(latest_project_session "$HOME/.claude/projects/$project_dir")"
  if [[ -n "$session_file" ]]; then
    basename "$session_file" .jsonl
    return
  fi

  session_file="$(latest_project_session "$HOME/.codex/projects/$project_dir")"
  if [[ -n "$session_file" ]]; then
    basename "$session_file" .jsonl
    return
  fi

  uuidgen 2>/dev/null || echo "unknown"
}

template_path() {
  if [[ -n "$HANDOFF_TEMPLATE" ]]; then
    printf '%s\n' "$HANDOFF_TEMPLATE"
  else
    printf '%s\n' "$(skill_dir)/templates/handoff.md.tpl"
  fi
}

resolve_dir() {
  printf '%s\n' "${HANDOFF_DIR:-$(default_dir)}"
}

ensure_dir() {
  local dir
  dir="$(resolve_dir)"
  mkdir -p "$dir"
  printf '%s\n' "$dir"
}

abs_path() {
  local path="$1"
  local dir
  dir="$(cd "$(dirname "$path")" && pwd)"
  printf '%s/%s\n' "$dir" "$(basename "$path")"
}

latest_doc_path() {
  local dir index latest_id
  dir="$(resolve_dir)"
  index="$dir/INDEX.md"

  if [[ -f "$index" ]]; then
    latest_id="$(tail -n +"5" "$index" | awk -F'|' '
      NF >= 3 {
        id=$2
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", id)
        if (id != "") latest=id
      }
      END { print latest }
    ')"

    if [[ -n "$latest_id" && -f "$dir/$latest_id.md" ]]; then
      abs_path "$dir/$latest_id.md"
      return 0
    fi
  fi

  local files=()
  shopt -s nullglob
  files=("$dir"/HO-*.md)
  shopt -u nullglob

  if [[ ${#files[@]} -eq 0 ]]; then
    echo "错误：未找到任何 Handoff 文档" >&2
    exit 1
  fi

  abs_path "$(ls -t "${files[@]}" 2>/dev/null | head -n 1)"
}

resolve_doc_path() {
  local ref="$1"
  local filepath

  if [[ "$ref" == "latest" ]]; then
    latest_doc_path
    return 0
  fi

  if [[ -f "$ref" ]]; then
    abs_path "$ref"
    return 0
  fi

  filepath="$(resolve_dir)/$ref.md"
  if [[ ! -f "$filepath" ]]; then
    echo "错误：未找到 $filepath" >&2
    exit 1
  fi

  abs_path "$filepath"
}

render_resume_prompt() {
  local filepath="$1"

  cat <<EOF
Read $filepath first. Treat it as the sole context carried over from the previous conversation. Do not ask the user to restate background. First provide a 3-5 bullet recovery preview covering the current task, current status, key files, next step, and whether "待确认" is blocking. Ask whether to continue executing. Only after the user agrees should you execute the documented "下一步". If "待确认" contains a blocking item, ask only that one blocking question.
EOF
}

load_handoff_template() {
  local path
  path="$(template_path)"

  if [[ ! -f "$path" ]]; then
    echo "错误：未找到模板 $path" >&2
    exit 1
  fi

  cat "$path"
}

render_decisions_block() {
  if [[ ${#decisions[@]} -eq 0 ]]; then
    printf '%s\n' "- 无"
    return
  fi

  local item
  for item in "${decisions[@]+"${decisions[@]}"}"; do
    printf '%s\n' "- $item"
  done
}

render_progress_block() {
  if [[ ${#completed[@]} -eq 0 && ${#failed[@]} -eq 0 && ${#verifications[@]} -eq 0 ]]; then
    printf '%s\n' "- 无"
    return
  fi

  local item
  for item in "${completed[@]+"${completed[@]}"}"; do
    printf '%s\n' "- ✅ 已完成：$item"
  done
  for item in "${failed[@]+"${failed[@]}"}"; do
    printf '%s\n' "- ❌ 放弃：$item"
  done
  for item in "${verifications[@]+"${verifications[@]}"}"; do
    printf '%s\n' "- $item"
  done
}

render_files_block() {
  if [[ ${#files[@]} -eq 0 ]]; then
    printf '%s\n' "- 无"
    return
  fi

  local item
  for item in "${files[@]+"${files[@]}"}"; do
    printf '%s\n' "- $item"
  done
}

render_constraints_block() {
  if [[ ${#constraints[@]} -eq 0 ]]; then
    printf '%s\n' "- 无"
    return
  fi

  local item
  for item in "${constraints[@]+"${constraints[@]}"}"; do
    printf '%s\n' "- $item"
  done
}

render_todos_block() {
  if [[ ${#todos[@]} -eq 0 ]]; then
    printf '%s\n' "- 无"
    return
  fi

  local item
  for item in "${todos[@]+"${todos[@]}"}"; do
    printf '%s\n' "- [ ] $item"
  done
}

render_nexts_block() {
  local i=1
  local item

  for item in "${nexts[@]+"${nexts[@]}"}"; do
    printf '%s\n' "$i. $item"
    ((i++))
  done
}

render_create_document() {
  local template
  template="$(load_handoff_template)"

  template="${template//__TOPIC__/$topic}"
  template="${template//__TIMESTAMP__/$ts}"
  template="${template//__HANDOFF_ID__/$hid}"
  template="${template//__SESSION_ID__/$session}"
  template="${template//__TASK__/$task}"
  template="${template//__STATUS__/$status}"
  template="${template//__DECISIONS__/$(render_decisions_block)}"
  template="${template//__PROGRESS__/$(render_progress_block)}"
  template="${template//__FILES__/$(render_files_block)}"
  template="${template//__CONSTRAINTS__/$(render_constraints_block)}"
  template="${template//__TODOS__/$(render_todos_block)}"
  template="${template//__NEXT_STEPS__/$(render_nexts_block)}"
  template="${template//__PENDING__/- $pending}"

  printf '%s\n' "$template"
}

find_existing_section() {
  local doc="$1"
  shift

  local fallback="$1"
  local header
  for header in "$@"; do
    if printf '%s\n' "$doc" | grep -Fqx "$header"; then
      printf '%s\n' "$header"
      return 0
    fi
  done

  printf '%s\n' "$fallback"
}

remove_section_placeholders() {
  local doc="$1" header="$2"

  printf '%s\n' "$doc" | awk -v hdr="$header" '
    $0 == hdr { in_sec=1; print; next }
    /^## / { in_sec=0 }
    in_sec && ($0 == "- 无" || $0 == "- （无）" || $0 == "无") { next }
    { print }
  '
}

append_bullet_to_section() {
  local doc="$1" header="$2" item="$3"
  doc="$(remove_section_placeholders "$doc" "$header")"

  printf '%s\n' "$doc" | awk -v hdr="$header" -v item="$item" '
    $0 == hdr { in_target=1 }
    in_target && /^$/ { print "- " item; in_target=0 }
    { print }
    END { if (in_target) print "- " item }
  '
}

append_numbered_to_section() {
  local doc="$1" header="$2" item="$3"
  local next_num

  doc="$(remove_section_placeholders "$doc" "$header")"
  next_num="$(printf '%s\n' "$doc" | awk -v hdr="$header" '
    $0 == hdr { in_sec=1; next }
    /^## / { in_sec=0 }
    in_sec && match($0, /^[0-9]+\./) {
      num=substr($0, 1, RLENGTH - 1) + 0
      if (num > max) max=num
    }
    END { print max + 1 }
  ')"

  printf '%s\n' "$doc" | awk -v hdr="$header" -v item="$item" -v num="$next_num" '
    $0 == hdr { in_target=1 }
    in_target && /^$/ { print num ". " item; in_target=0 }
    { print }
    END { if (in_target) print num ". " item }
  '
}

extract_section() {
  local doc="$1" header="$2"

  printf '%s\n' "$doc" | awk -v hdr="$header" '
    $0 == hdr { in_sec=1; next }
    in_sec && /^## / { exit }
    in_sec { print }
  '
}

section_items_inline() {
  local text="$1" limit="${2:-0}"

  printf '%s\n' "$text" | sed -E 's/^[[:space:]]*([-*]|[0-9]+\.)[[:space:]]*//' | sed '/^[[:space:]]*$/d' | awk -v limit="$limit" '
    { items[++n]=$0 }
    END {
      max=n
      if (limit > 0 && max > limit) max=limit
      for (i=1; i<=max; i++) {
        printf "%s%s", items[i], (i < max ? "; " : "")
      }
    }
  '
}

render_resume_preview() {
  local filepath="$1"
  local content task_header status_header files_header next_header pending_header
  local task status files next pending question_next

  content="$(cat "$filepath")"
  task_header="$(find_existing_section "$content" "## 当前任务" "## 当前任务")"
  status_header="$(find_existing_section "$content" "## 当前状态" "## 当前状态")"
  files_header="$(find_existing_section "$content" "## 关键文件" "## 关键文件变更")"
  next_header="$(find_existing_section "$content" "## 下一步" "## 下一步（按顺序执行）")"
  pending_header="$(find_existing_section "$content" "## 待确认" "## 待确认")"

  task="$(section_items_inline "$(extract_section "$content" "$task_header")" 1)"
  status="$(section_items_inline "$(extract_section "$content" "$status_header")" 1)"
  files="$(section_items_inline "$(extract_section "$content" "$files_header")" 3)"
  next="$(section_items_inline "$(extract_section "$content" "$next_header")" 1)"
  pending="$(section_items_inline "$(extract_section "$content" "$pending_header")" 1)"

  [[ -n "$task" ]] || task="未记录"
  [[ -n "$status" ]] || status="未记录"
  [[ -n "$files" ]] || files="未记录"
  [[ -n "$next" ]] || next="未记录"
  [[ -n "$pending" ]] || pending="无"

  if [[ "$pending" == "无" ]]; then
    question_next="$next"
  else
    question_next="$next；阻塞项：$pending"
  fi

  printf '%s\n' "已恢复 Handoff："
  printf '%s\n' "- 当前任务：$task"
  printf '%s\n' "- 当前状态：$status"
  printf '%s\n' "- 关键文件：$files"
  printf '%s\n' "- 下一步：$next"
  printf '%s\n' "- 待确认：$pending"
  printf '\n%s\n' "我已恢复现场，下一步是：${question_next}。是否继续执行？"
}

# ======================== create ========================
cmd_create() {
  local topic="" task="" status="" pending="无" session="" output=""
  local -a completed=() decisions=() constraints=() files=() nexts=()
  local -a failed=() verifications=() todos=()

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -t|--topic)        topic="$2"; shift 2 ;;
      --task)            task="$2"; shift 2 ;;
      --status)          status="$2"; shift 2 ;;
      --completed)       completed+=("$2"); shift 2 ;;
      --decisions)       decisions+=("$2"); shift 2 ;;
      --constraints)     constraints+=("$2"); shift 2 ;;
      --files)           files+=("$2"); shift 2 ;;
      --next)            nexts+=("$2"); shift 2 ;;
      --failed)          failed+=("$2"); shift 2 ;;
      --verification)    verifications+=("$2"); shift 2 ;;
      --todo)            todos+=("$2"); shift 2 ;;
      --pending)         pending="$2"; shift 2 ;;
      --session)         session="$2"; shift 2 ;;
      -o|--output)       output="$2"; shift 2 ;;
      *)                 echo "未知参数: $1" >&2; exit 1 ;;
    esac
  done

  [[ -z "$topic" ]]  && { echo "错误：--topic 必填" >&2; exit 1; }
  [[ -z "$task" ]]   && { echo "错误：--task 必填" >&2; exit 1; }
  [[ -z "$status" ]] && { echo "错误：--status 必填" >&2; exit 1; }
  [[ ${#nexts[@]} -eq 0 ]] && { echo "错误：至少提供一个 --next，确保新对话可以继续执行" >&2; exit 1; }

  if [[ -z "$session" ]]; then
    session="$(autodetect_session_id)"
  fi

  local ts hid
  ts="$(now_ts)"
  hid="HO-$(now_id)"

  if [[ -n "$output" ]]; then
    render_create_document > "$output"
    echo "✅ 已生成 Handoff 草稿：$(abs_path "$output")"
  else
    render_create_document
  fi
}

# ======================== save ========================
cmd_save() {
  local file=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -f|--file) file="$2"; shift 2 ;;
      --dir)     HANDOFF_DIR="$2"; shift 2 ;;
      *)         echo "未知参数: $1" >&2; exit 1 ;;
    esac
  done

  local dir
  dir="$(ensure_dir)"

  local content
  if [[ -n "$file" ]]; then
    content="$(cat "$file")"
  else
    content="$(cat)"
  fi

  local hid ts topic session
  hid="$(printf '%s\n' "$content" | grep -oE 'HO-[0-9]{8}-[0-9]{4}(-[0-9a-f]{8})?' | head -1)"
  ts="$(printf '%s\n' "$content" | grep '^- 时间：' | head -1 | sed 's/^- 时间：//')"
  topic="$(printf '%s\n' "$content" | grep '^# Handoff：' | head -1 | sed 's/^# Handoff：//')"
  session="$(printf '%s\n' "$content" | grep '^- Session ID：' | head -1 | sed 's/^- Session ID：//')"

  if [[ -z "$hid" ]]; then
    echo "错误：无法从文档中解析 Handoff ID" >&2
    exit 1
  fi

  local filepath="$dir/$hid.md"
  printf '%s\n' "$content" > "$filepath"

  local index="$dir/INDEX.md"
  if [[ ! -f "$index" ]]; then
    {
      echo "# Handoff 索引"
      echo ""
      echo "| Handoff ID | 时间 | 主题 | Session ID |"
      echo "|---|---|---|---|"
    } > "$index"
  fi

  if ! grep -q "$hid" "$index" 2>/dev/null; then
    echo "| $hid | $ts | $topic | $session |" >> "$index"
  fi

  local abs_filepath abs_index
  abs_filepath="$(abs_path "$filepath")"
  abs_index="$(abs_path "$index")"

  echo "✅ 已保存：$abs_filepath"
  echo "✅ 索引已更新：$abs_index"
  echo ""
  echo "新对话首条消息："
  render_resume_prompt "$abs_filepath"
}

# ======================== list ========================
cmd_list() {
  local limit=10

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -n|--limit) limit="$2"; shift 2 ;;
      --dir)      HANDOFF_DIR="$2"; shift 2 ;;
      *)          echo "未知参数: $1" >&2; exit 1 ;;
    esac
  done

  local index
  index="$(resolve_dir)/INDEX.md"

  if [[ ! -f "$index" ]]; then
    echo "暂无 Handoff 记录"
    return
  fi

  head -4 "$index"
  tail -n +"5" "$index" | tail -n "$limit"
}

# ======================== show ========================
cmd_show() {
  local hid=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dir) HANDOFF_DIR="$2"; shift 2 ;;
      *)     hid="$1"; shift ;;
    esac
  done

  if [[ -z "$hid" ]]; then
    echo "用法：handoff show <Handoff-ID|path>" >&2
    exit 1
  fi

  cat "$(resolve_doc_path "$hid")"
}

# ======================== resume ========================
cmd_resume() {
  local ref=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dir) HANDOFF_DIR="$2"; shift 2 ;;
      *)     ref="$1"; shift ;;
    esac
  done

  if [[ -z "$ref" ]]; then
    echo "用法：handoff resume <Handoff-ID|path|latest>" >&2
    exit 1
  fi

  render_resume_preview "$(resolve_doc_path "$ref")"
}

# ======================== prompt ========================
cmd_prompt() {
  local ref="" inline=0

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dir)    HANDOFF_DIR="$2"; shift 2 ;;
      --inline) inline=1; shift ;;
      *)        ref="$1"; shift ;;
    esac
  done

  if [[ -z "$ref" ]]; then
    echo "用法：handoff prompt <Handoff-ID|path|latest> [--inline]" >&2
    exit 1
  fi

  local filepath
  filepath="$(resolve_doc_path "$ref")"

  if [[ "$inline" -eq 1 ]]; then
    local content
    content="$(cat "$filepath")"
    printf '%s\n\n' "Read the handoff below and treat it as the sole context carried over from the previous conversation. Do not ask the user to restate background. First provide a 3-5 bullet recovery preview covering the current task, current status, key files, next step, and whether \"待确认\" is blocking. Ask whether to continue executing. Only after the user agrees should you execute the documented \"下一步\". If \"待确认\" contains a blocking item, ask only that one blocking question."
    printf '%s\n\n' "Path: $filepath"
    printf '```markdown\n%s\n```\n' "$content"
  else
    render_resume_prompt "$filepath"
  fi
}

# ======================== edit ========================
cmd_edit() {
  local hid=""
  local topic="" task="" status="" pending=""
  local -a add_completed=() add_decisions=() add_files=() add_nexts=()

  if [[ $# -gt 0 && ! "$1" =~ ^-- ]]; then
    hid="$1"; shift
  fi

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --topic)          topic="$2"; shift 2 ;;
      --task)           task="$2"; shift 2 ;;
      --status)         status="$2"; shift 2 ;;
      --pending)        pending="$2"; shift 2 ;;
      --next)           add_nexts+=("$2"); shift 2 ;;
      --add-completed)  add_completed+=("$2"); shift 2 ;;
      --add-decision)   add_decisions+=("$2"); shift 2 ;;
      --add-file)       add_files+=("$2"); shift 2 ;;
      --dir)            HANDOFF_DIR="$2"; shift 2 ;;
      *)                echo "未知参数: $1" >&2; exit 1 ;;
    esac
  done

  if [[ -z "$hid" ]]; then
    echo "用法：handoff edit <Handoff-ID|path> [options]" >&2
    exit 1
  fi

  local filepath
  filepath="$(resolve_doc_path "$hid")"

  local content
  content="$(cat "$filepath")"

  if [[ -n "$topic" ]]; then
    content="$(printf '%s\n' "$content" | sed "s/^# Handoff：.*/# Handoff：$topic/")"
  fi
  if [[ -n "$task" ]]; then
    content="$(printf '%s\n' "$content" | awk -v val="$task" '/^## 当前任务$/{print; getline; print val; next}1')"
  fi
  if [[ -n "$status" ]]; then
    content="$(printf '%s\n' "$content" | awk -v val="$status" '/^## 当前状态$/{print; getline; print val; next}1')"
  fi
  if [[ -n "$pending" ]]; then
    content="$(printf '%s\n' "$content" | awk -v val="$pending" '/^## 待确认$/{print; getline; print "- " val; next}1')"
  fi

  local progress_header decisions_header files_header next_header
  progress_header="$(find_existing_section "$content" "## 进展" "## 已完成")"
  decisions_header="$(find_existing_section "$content" "## 关键决策" "## 架构决策（不可压缩）")"
  files_header="$(find_existing_section "$content" "## 关键文件" "## 关键文件变更")"
  next_header="$(find_existing_section "$content" "## 下一步" "## 下一步（按顺序执行）")"

  for item in "${add_completed[@]+"${add_completed[@]}"}"; do
    if [[ -n "$item" ]]; then
      if [[ "$progress_header" == "## 进展" ]]; then
        content="$(append_bullet_to_section "$content" "$progress_header" "✅ 已完成：$item")"
      else
        content="$(append_bullet_to_section "$content" "$progress_header" "✅ $item")"
      fi
    fi
  done

  for item in "${add_decisions[@]+"${add_decisions[@]}"}"; do
    [[ -n "$item" ]] && content="$(append_bullet_to_section "$content" "$decisions_header" "$item")"
  done

  for item in "${add_files[@]+"${add_files[@]}"}"; do
    [[ -n "$item" ]] && content="$(append_bullet_to_section "$content" "$files_header" "$item")"
  done

  for item in "${add_nexts[@]+"${add_nexts[@]}"}"; do
    [[ -n "$item" ]] && content="$(append_numbered_to_section "$content" "$next_header" "$item")"
  done

  printf '%s\n' "$content" > "$filepath"
  echo "✅ 已更新：$filepath"
  echo "---"
  cat "$filepath"
}

# ======================== help ========================
cmd_help() {
  cat <<'EOF'
handoff - 上下文交接文档管理工具 v1.6.0

用法：handoff <command> [options]

命令：
  create    创建新的 Handoff 草稿（仅渲染，不做确认）
  save      保存 Handoff 文档（从 stdin 或文件）并更新索引
  list      列出所有 Handoff 记录
  show      显示指定 Handoff 文档
  resume    输出恢复预览，并询问是否继续执行
  prompt    生成新对话的首条消息
  edit      编辑指定 Handoff 文档的字段
  help      显示帮助信息

注意：
  确认交互由 agent/宿主 UI 负责。自动/手动压缩前的 Handoff 由父 agent 审核 subagent 输出后直接保存；
  非压缩场景下主动切换会话时，运行 save 前应先向用户展示完整草稿并获得明确确认。

create 参数：
  -t, --topic <主题>        主题（必填）
  --task <任务>             当前任务（必填）
  --status <状态>           当前状态（必填）
  --completed <事项>        已完成事项（可多次指定，自动加 ✅）
  --decisions <决策>        关键决策（可多次指定，不可压缩）
  --failed <方案>           失败方案及原因（可多次指定，自动加 ❌）
  --verification <状态>     进展中的验证项（可多次指定，如 "✅ npm test — 42 passed"）
  --constraints <约束>      关键约束（可多次指定）
  --files <文件>            关键文件（可多次指定，格式 "path:line：说明"）
  --todo <待办>             遗留事项/回滚项（可多次指定）
  --next <动作>             下一步（至少一次，自动编号）
  --pending <待确认>        待确认项（默认"无"）
  --session <ID>            Session ID（不指定时自动探测当前 agent/session）
  -o, --output <文件>       将草稿写入文件；不指定则输出到 stdout

save 参数：
  -f, --file <文件>         从文件读取（不指定则从 stdin）
  --dir <目录>              保存目录（默认 ~/.handoffs/，优先于 HANDOFF_DIR 环境变量）

list 参数：
  -n, --limit <N>           最近 N 条（默认 10）
  --dir <目录>              目录（默认 ~/.handoffs/，优先于 HANDOFF_DIR 环境变量）

show 参数：
  <Handoff-ID|path|latest>  Handoff ID、完整路径或 latest
  --dir <目录>              目录（默认 ~/.handoffs/，优先于 HANDOFF_DIR 环境变量）

resume 参数：
  <Handoff-ID|path|latest>  Handoff ID、完整路径或 latest
  --dir <目录>              目录（默认 ~/.handoffs/，优先于 HANDOFF_DIR 环境变量）

prompt 参数：
  <Handoff-ID|path|latest>  Handoff ID、完整路径或 latest
  --inline                  内联完整文档，便于直接粘贴到新对话
  --dir <目录>              目录（默认 ~/.handoffs/，优先于 HANDOFF_DIR 环境变量）

edit 参数：
  <Handoff-ID|path|latest>  Handoff ID、完整路径或 latest（必填）
  --topic <主题>            修改主题
  --task <任务>             修改当前任务
  --status <状态>           修改当前状态
  --pending <待确认>        修改待确认
  --next <动作>             追加下一步
  --add-completed <事项>    追加已完成事项
  --add-decision <决策>     追加关键决策
  --add-file <文件>         追加关键文件
  --dir <目录>              目录（默认 ~/.handoffs/，优先于 HANDOFF_DIR 环境变量）

目录解析优先级：
  1. --dir
  2. HANDOFF_DIR 环境变量
  3. 默认值 => ~/.handoffs

模板解析优先级：
  1. HANDOFF_TEMPLATE 环境变量
  2. 默认值 => <skill>/templates/handoff.md.tpl

示例：
  handoff create -t "重构登录模块" --task "重构用户认证流程" --status "进行中，已完成 token 验证" \
    --completed "移除旧 session 逻辑" --completed "新增 JWT 验证中间件" \
    --verification "✅ npm test — 42 passed" \
    --next "实现 refresh token 端点" --files "src/auth/jwt.ts:42：核心验证逻辑" > draft.md

  handoff save -f draft.md

  handoff resume latest
  handoff prompt HO-20260317-1535-ab12cd34
  handoff prompt HO-20260317-1535-ab12cd34 --inline > next-session.txt

  handoff list -n 5
  handoff show HO-20260317-1535-ab12cd34
  handoff edit HO-20260317-1535-ab12cd34 --status "已完成" --add-completed "refresh token 端点已实现"
EOF
}

# ======================== main ========================
main() {
  if [[ $# -eq 0 ]]; then
    cmd_help
    exit 0
  fi

  local cmd="$1"; shift
  case "$cmd" in
    create)  cmd_create "$@" ;;
    save)    cmd_save "$@" ;;
    list)    cmd_list "$@" ;;
    show)    cmd_show "$@" ;;
    resume)  cmd_resume "$@" ;;
    prompt)  cmd_prompt "$@" ;;
    edit)    cmd_edit "$@" ;;
    help|-h|--help) cmd_help ;;
    --version|-v)   echo "handoff v$VERSION" ;;
    *)       echo "未知命令: $cmd（运行 handoff help 查看帮助）" >&2; exit 1 ;;
  esac
}

main "$@"
