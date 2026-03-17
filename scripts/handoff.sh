#!/usr/bin/env bash
set -euo pipefail

VERSION="1.2.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- Default handoff directory ---
default_dir() {
  echo ".handoffs"
}

: "${HANDOFF_DIR:=}"
now_ts() { date "+%Y-%m-%d %H:%M"; }
now_id() { date "+%Y%m%d-%H%M"; }

resolve_dir() {
  local d="${HANDOFF_DIR:-$(default_dir)}"
  mkdir -p "$d"
  echo "$d"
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

# ======================== create ========================
cmd_create() {
  local topic="" task="" status="" pending="无" session=""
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
      --dir)             HANDOFF_DIR="$2"; shift 2 ;;
      *)                 echo "未知参数: $1" >&2; exit 1 ;;
    esac
  done

  # Validate required
  [[ -z "$topic" ]]  && { echo "错误：--topic 必填" >&2; exit 1; }
  [[ -z "$task" ]]   && { echo "错误：--task 必填" >&2; exit 1; }
  [[ -z "$status" ]] && { echo "错误：--status 必填" >&2; exit 1; }

  # Session ID fallback
  if [[ -z "$session" ]]; then
    session="${SESSION_ID:-$(uuidgen 2>/dev/null || echo "unknown")}"
  fi

  local ts
  ts="$(now_ts)"
  local hid="HO-$(now_id)"
  local dir
  dir="$(resolve_dir)"
  local filepath="$dir/$hid.md"

  # Build document
  {
    echo "# Handoff：$topic"
    echo ""
    echo "- 时间：$ts"
    echo "- Handoff ID：$hid"
    echo "- Session ID：$session"
    echo ""
    echo "## 当前任务"
    echo "$task"
    echo ""
    echo "## 当前状态"
    echo "$status"
    echo ""

    echo "## 关键决策"
    if [[ ${#decisions[@]} -eq 0 ]]; then
      echo "- 无"
    else
      for item in "${decisions[@]}"; do
        echo "- $item"
      done
    fi
    echo ""

    echo "## 进展"
    if [[ ${#completed[@]} -eq 0 && ${#failed[@]} -eq 0 && ${#verifications[@]} -eq 0 ]]; then
      echo "- 无"
    else
      for item in "${completed[@]}"; do
        echo "- ✅ 已完成：$item"
      done
      for item in "${failed[@]}"; do
        echo "- ❌ 放弃：$item"
      done
      for item in "${verifications[@]}"; do
        echo "- $item"
      done
    fi
    echo ""

    echo "## 关键文件"
    if [[ ${#files[@]} -eq 0 ]]; then
      echo "- 无"
    else
      for item in "${files[@]}"; do
        echo "- $item"
      done
    fi
    echo ""

    echo "## 关键约束"
    if [[ ${#constraints[@]} -eq 0 ]]; then
      echo "- 无"
    else
      for item in "${constraints[@]}"; do
        echo "- $item"
      done
    fi
    echo ""

    echo "## 遗留事项"
    if [[ ${#todos[@]} -eq 0 ]]; then
      echo "- 无"
    else
      for item in "${todos[@]}"; do
        echo "- [ ] $item"
      done
    fi
    echo ""

    echo "## 下一步"
    if [[ ${#nexts[@]} -eq 0 ]]; then
      echo "- 无"
    else
      local i=1
      for item in "${nexts[@]}"; do
        echo "$i. $item"
        ((i++))
      done
    fi
    echo ""

    echo "## 待确认"
    echo "- $pending"
  } > "$filepath"

  echo "✅ 已生成 Handoff 文档：$filepath"
  echo "---"
  cat "$filepath"
}

# ======================== save ========================
cmd_save() {
  local file="" dir=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -f|--file) file="$2"; shift 2 ;;
      --dir)     HANDOFF_DIR="$2"; shift 2 ;;
      *)         echo "未知参数: $1" >&2; exit 1 ;;
    esac
  done

  dir="$(resolve_dir)"
  local content
  if [[ -n "$file" ]]; then
    content="$(cat "$file")"
  else
    content="$(cat)"
  fi

  # Parse fields from content
  local hid ts topic session
  hid="$(echo "$content" | grep -oE 'HO-[0-9]{8}-[0-9]{4}' | head -1)"
  ts="$(echo "$content" | grep '^- 时间：' | head -1 | sed 's/^- 时间：//')"
  topic="$(echo "$content" | grep '^# Handoff：' | head -1 | sed 's/^# Handoff：//')"
  session="$(echo "$content" | grep '^- Session ID：' | head -1 | sed 's/^- Session ID：//')"

  if [[ -z "$hid" ]]; then
    echo "错误：无法从文档中解析 Handoff ID" >&2
    exit 1
  fi

  local filepath="$dir/$hid.md"
  echo "$content" > "$filepath"

  # Update index
  local index="$dir/INDEX.md"
  if [[ ! -f "$index" ]]; then
    {
      echo "# Handoff 索引"
      echo ""
      echo "| Handoff ID | 时间 | 主题 | Session ID |"
      echo "|---|---|---|---|"
    } > "$index"
  fi

  # Avoid duplicate entries
  if ! grep -q "$hid" "$index" 2>/dev/null; then
    echo "| $hid | $ts | $topic | $session |" >> "$index"
  fi

  echo "✅ 已保存：$filepath"
  echo "✅ 索引已更新：$index"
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

  local dir
  dir="$(resolve_dir)"
  local index="$dir/INDEX.md"

  if [[ ! -f "$index" ]]; then
    echo "暂无 Handoff 记录"
    return
  fi

  # Print header + last N data rows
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
    echo "用法：handoff show <Handoff-ID>" >&2
    exit 1
  fi

  local dir
  dir="$(resolve_dir)"
  local filepath="$dir/$hid.md"

  if [[ ! -f "$filepath" ]]; then
    echo "错误：未找到 $filepath" >&2
    exit 1
  fi

  cat "$filepath"
}

# ======================== edit ========================
cmd_edit() {
  local hid=""
  local topic="" task="" status="" pending=""
  local -a add_completed=() add_decisions=() add_files=() add_nexts=()

  # First positional arg is HID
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
    echo "用法：handoff edit <Handoff-ID> [options]" >&2
    exit 1
  fi

  local dir
  dir="$(resolve_dir)"
  local filepath="$dir/$hid.md"

  if [[ ! -f "$filepath" ]]; then
    echo "错误：未找到 $filepath" >&2
    exit 1
  fi

  local content
  content="$(cat "$filepath")"

  # Replace simple single-line fields
  if [[ -n "$topic" ]]; then
    content="$(echo "$content" | sed "s/^# Handoff：.*/# Handoff：$topic/")"
  fi
  if [[ -n "$task" ]]; then
    # Replace line after "## 当前任务"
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

  echo "$content" > "$filepath"
  echo "✅ 已更新：$filepath"
  echo "---"
  cat "$filepath"
}

# ======================== help ========================
cmd_help() {
  cat <<'EOF'
handoff - 上下文交接文档管理工具 v1.2.0

用法：handoff <command> [options]

命令：
  create    创建新的 Handoff 文档
  save      保存已确认的 Handoff 文档（从 stdin 或文件）并更新索引
  list      列出所有 Handoff 记录
  show      显示指定 Handoff 文档
  edit      编辑指定 Handoff 文档的字段
  help      显示帮助信息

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
  --next <动作>             下一步（可多次指定，自动编号）
  --pending <待确认>        待确认项（默认"无"）
  --session <ID>           Session ID（默认读取环境变量）
  --dir <目录>             保存目录（默认 .handoffs/，优先于 HANDOFF_DIR 环境变量）

save 参数：
  -f, --file <文件>        从文件读取（不指定则从 stdin）
  --dir <目录>             保存目录（默认 .handoffs/，优先于 HANDOFF_DIR 环境变量）

list 参数：
  -n, --limit <N>          最近 N 条（默认 10）
  --dir <目录>             目录（默认 .handoffs/，优先于 HANDOFF_DIR 环境变量）

show 参数：
  <Handoff-ID>             Handoff ID（如 HO-20260317-1535）
  --dir <目录>             目录（默认 .handoffs/，优先于 HANDOFF_DIR 环境变量）

edit 参数：
  <Handoff-ID>             Handoff ID（必填）
  --topic <主题>           修改主题
  --task <任务>            修改当前任务
  --status <状态>          修改当前状态
  --pending <待确认>       修改待确认
  --next <动作>            追加下一步
  --add-completed <事项>   追加已完成事项
  --add-decision <决策>    追加关键决策
  --add-file <文件>        追加关键文件
  --dir <目录>             目录（默认 .handoffs/，优先于 HANDOFF_DIR 环境变量）

目录解析优先级：
  1. --dir
  2. HANDOFF_DIR 环境变量
  3. 默认值 => .handoffs

示例：
  handoff create -t "重构登录模块" --task "重构用户认证流程" --status "进行中，已完成 token 验证" \
    --completed "移除旧 session 逻辑" --completed "新增 JWT 验证中间件" \
    --verification "✅ npm test — 42 passed" \
    --next "实现 refresh token 端点" --files "src/auth/jwt.ts:42：核心验证逻辑"

  handoff list -n 5

  handoff show HO-20260317-1535

  handoff edit HO-20260317-1535 --status "已完成" --add-completed "refresh token 端点已实现"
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
    edit)    cmd_edit "$@" ;;
    help|-h|--help) cmd_help ;;
    --version|-v)   echo "handoff v$VERSION" ;;
    *)       echo "未知命令: $cmd（运行 handoff help 查看帮助）" >&2; exit 1 ;;
  esac
}

main "$@"
