#!/usr/bin/env bash
# Stop hook
# If Claude edited code files since the user's last message but ran no verification
# command (test/lint/typecheck/build), block the stop ONCE with a reminder so Claude
# verifies or explains why it can't. Uses stop_hook_active to prevent loops.
# Edits to docs only (*.md, *.txt, *.rst) do not trigger the reminder.
# Otherwise, if the whole session was non-trivial (>= 1 git commit or >= 10 edits), show the
# user a one-time, non-blocking suggestion to run /retro. It never runs /retro itself.
# The "already suggested" marker lives in $CLAUDE_HOOK_STATE_DIR (default ~/.local/state/claude-hooks).

command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
active=$(printf '%s' "$input" | jq -r '.stop_hook_active // false' 2>/dev/null)
tp=$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null)
[ -n "$tp" ] && [ -f "$tp" ] || exit 0

result=$(jq -c -s '
  def is_prompt:
    .type=="user" and (.isMeta|not) and
    ( (.message.content|type)=="string"
      or ((.message.content|type)=="array" and ([.message.content[]?|select(.type=="tool_result")]|length)==0) );
  ([range(0;length) as $i | select(.[$i]|is_prompt) | $i] | last // -1) as $last
  | [ .[] | select(.type=="assistant") | .message.content[]? | select(.type=="tool_use") ] as $all
  | [ .[($last+1):][] | select(.type=="assistant") | .message.content[]? | select(.type=="tool_use") ] as $uses
  | { session_edits: [ $all[] | select(.name|test("^(Edit|Write|MultiEdit|NotebookEdit)$")) ] | length,
      commits: [ $all[] | select(.name=="Bash") | (.input.command // "")
                 | select(test("(^|[;&|(\\n]\\s*)git(\\s+-\\S+(\\s+[^-\\s]\\S*)?)*\\s+commit\\b")) ] | length,
      edits:  [ $uses[] | select(.name|test("^(Edit|Write|MultiEdit|NotebookEdit)$"))
                | (.input.file_path // .input.notebook_path // "")
                | select(test("\\.(md|txt|rst)$")|not) ] | length,
      checks: [ $uses[] | select(.name=="Bash") | (.input.command // "")
                | select(test("(\\btest|lint|tsc|typecheck|type-check|build|check|pytest|vitest|jest|mvn|gradle|cargo|go (test|vet)|ruff|eslint|mypy|flutter (test|analyze))"; "i")) ] | length }
' "$tp" 2>/dev/null) || exit 0

edits=$(printf '%s' "$result" | jq -r '.edits // 0')
checks=$(printf '%s' "$result" | jq -r '.checks // 0')

# stop_hook_active: Claude is already continuing after a block, so never block again (prevents loops).
if [ "$active" != "true" ] && [ "${edits:-0}" -gt 0 ] && [ "${checks:-0}" -eq 0 ]; then
  jq -n --arg n "$edits" '{
    decision: "block",
    reason: ("Verification before completion: you edited \($n) code file(s) this turn but ran no test, lint, typecheck or build command. Run the project verification command and show its output, or state clearly why verification is not possible. Do not claim the task is done without evidence.")
  }'
  exit 0   # the verify reminder wins; /retro can be suggested at a later stop
fi

# Non-trivial session: suggest /retro once per session. Suggestion only (systemMessage, no block).
commits=$(printf '%s' "$result" | jq -r '.commits // 0')
sedits=$(printf '%s' "$result" | jq -r '.session_edits // 0')
if [ "${commits:-0}" -gt 0 ] || [ "${sedits:-0}" -ge 10 ]; then
  sid=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null | tr -cd 'A-Za-z0-9_-')
  state="${CLAUDE_HOOK_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/claude-hooks}/retro-suggested"
  if [ -n "$sid" ] && [ ! -e "$state/$sid" ] && mkdir -p "$state" 2>/dev/null; then
    # Print first, then mark: a failed print must not suppress the suggestion for good.
    jq -n --arg c "$commits" --arg e "$sedits" '{
      systemMessage: ("Non-trivial session (\($c) commit(s), \($e) edit(s)). Consider running /retro to capture environment improvements for next time.")
    }' && : > "$state/$sid"
  fi
fi
exit 0
