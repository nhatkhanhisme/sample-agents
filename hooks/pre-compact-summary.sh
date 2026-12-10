#!/usr/bin/env bash
# PreCompact hook
# Saves a mechanical session snapshot into the project's persistent memory folder before
# context is compacted:
#   ~/.claude/projects/<encoded-cwd>/memory/sessions/YYYY-MM-DD-HHMM-<session8>.md
# Content: recent user prompts (truncated), files edited, git branch/status.
# Tool outputs are NOT copied (avoids leaking secrets from command output).
# Adds ONE index line to MEMORY.md the first time only; never rewrites existing memory files.
# Always exits 0 so compaction is never blocked.

command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
tp=$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null)
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)
sid=$(printf '%s' "$input" | jq -r '.session_id // "unknown"' 2>/dev/null)
trigger=$(printf '%s' "$input" | jq -r '.trigger // "unknown"' 2>/dev/null)
[ -n "$cwd" ] && [ -n "$tp" ] && [ -f "$tp" ] || exit 0

cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
enc=$(printf '%s' "$cwd" | sed 's/[^A-Za-z0-9-]/-/g')
memdir="$cfg/projects/$enc/memory"
outdir="$memdir/sessions"
umask 077
mkdir -p "$outdir" || exit 0
out="$outdir/$(date +%Y-%m-%d-%H%M)-${sid:0:8}.md"
[ -e "$out" ] && out="${out%.md}-$$.md"

prompts=$(jq -r '
  select(.type=="user" and (.isMeta|not))
  | .message.content
  | if type=="string" then . else ([.[]? | select(.type=="text") | .text] | join(" ")) end
  | select(test("^\\s*<(local-command-|task-notification)")|not)
  | gsub("<system-reminder>[\\s\\S]*?</system-reminder>"; "")
  | gsub("<command-name>(?<c>[^<]*)</command-name>[\\s\\S]*"; "\(.c)")
  | gsub("</?pasted_content[^>]*>"; "")
  | gsub("[\r\n\t]+";" ") | gsub("^\\s+|\\s+$";"")
  | select(length>0) | .[0:240]' "$tp" 2>/dev/null \
  | tail -15 | sed 's/^/- /')

files=$(jq -r '
  select(.type=="assistant") | .message.content[]?
  | select(.type=="tool_use" and (.name|test("^(Edit|Write|MultiEdit|NotebookEdit)$")))
  | (.input.file_path // .input.notebook_path // empty)' "$tp" 2>/dev/null | sort -u | sed 's/^/- /')

gitinfo=""
if cd "$cwd" 2>/dev/null && git rev-parse --git-dir >/dev/null 2>&1; then
  gitinfo="Branch: $(git branch --show-current 2>/dev/null)"$'\n\n'"Last commits:"$'\n'"$(git log --oneline -5 2>/dev/null | sed 's/^/- /')"$'\n\n'"Uncommitted:"$'\n'"$(git status --short 2>/dev/null | head -30 | sed 's/^/    /')"
fi

{
  printf -- '---\nname: session-%s\ndescription: PreCompact snapshot (%s) of session %s in %s\nmetadata:\n  type: project\n---\n\n' \
    "$(date +%Y%m%d-%H%M)" "$trigger" "${sid:0:8}" "$cwd"
  printf '## Recent user requests\n%s\n\n' "${prompts:-- (none captured)}"
  printf '## Files edited this session\n%s\n\n' "${files:-- (none)}"
  [ -n "$gitinfo" ] && printf '## Git state at compaction\n%s\n' "$gitinfo"
} > "$out"

# One-time index pointer so future sessions know the snapshots exist.
idx="$memdir/MEMORY.md"
if ! grep -qs 'sessions/' "$idx"; then
  printf -- '- [Session snapshots](sessions/) — PreCompact snapshots: recent requests, files edited, git state\n' >> "$idx"
fi
exit 0
