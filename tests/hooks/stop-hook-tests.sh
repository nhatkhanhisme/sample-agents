#!/usr/bin/env bash
# Usage: tests/hooks/stop-hook-tests.sh [path-to-stop-verify-reminder.sh]
# Tests the Stop hook (default: hooks/stop-verify-reminder.sh in this repo) with fixture transcripts.
# Expectations: none = no output; block = {"decision":"block"}; retro = {"systemMessage": "... /retro ..."} without a block.
# Requires jq.
here=$(cd "$(dirname "$0")" && pwd)
hook=${1:-$here/../../hooks/stop-verify-reminder.sh}
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export CLAUDE_HOOK_STATE_DIR="$tmp/state"   # per-session "retro suggested" markers go here
results="$tmp/results"; : > "$results"   # run() is in a pipeline subshell, so count via a file

# Transcript line builders (JSONL, same shape as Claude Code transcripts).
prompt() { jq -nc --arg t "$1" '{type:"user",message:{role:"user",content:$t}}'; }
use()    { jq -nc --arg n "$1" --arg k "$2" --arg v "$3" '{type:"assistant",message:{role:"assistant",content:[{type:"tool_use",id:"t",name:$n,input:{($k):$v}}]}}'
           jq -nc '{type:"user",message:{role:"user",content:[{type:"tool_result",tool_use_id:"t",content:"ok"}]}}'; }
edit()   { use Edit file_path "$1"; }
bash_()  { use Bash command "$1"; }

run() { # expect name session active < transcript
  local f; f=$(mktemp "$tmp/t-XXXX.jsonl"); cat > "$f"
  local out; out=$(jq -nc --arg p "$f" --arg s "$3" --argjson a "$4" '{transcript_path:$p,session_id:$s,stop_hook_active:$a,hook_event_name:"Stop"}' | bash "$hook" 2>/dev/null)
  local got=none
  if [ -n "$out" ]; then
    if [ "$(printf '%s' "$out" | jq -r '.decision // empty')" = block ]; then got=block
    elif printf '%s' "$out" | jq -e '.systemMessage | test("/retro")' >/dev/null 2>&1; then got=retro
    else got="other:$out"; fi
  fi
  if [ "$got" = "$1" ]; then s=PASS; else s=FAIL; fi; echo "$s" >> "$results"
  printf '%s  expect=%-5s got=%-5s %s\n' "$s" "$1" "$got" "$2"
}

echo "--- existing behavior: verify reminder ---"
{ prompt "fix it"; edit /p/a.ts; } | run block 'code edit, no check -> block' s1 false
{ prompt "fix it"; edit /p/a.ts; } | run none 'stop_hook_active -> nothing' s1 true
{ prompt "fix it"; edit /p/a.ts; bash_ "npm test"; } | run none 'code edit + test -> nothing' s2 false
{ prompt "docs"; edit /p/README.md; } | run none 'docs-only edit -> nothing' s3 false
{ prompt "hi"; } | run none 'no edits -> nothing' s4 false

echo "--- /retro suggestion ---"
{ prompt "fix"; edit /p/a.ts; bash_ "npm test"; bash_ 'git add a.ts && git commit -m "fix: a"'; } | run retro 'commit made -> suggest /retro' s5 false
{ prompt "fix"; edit /p/a.ts; bash_ "npm test"; bash_ 'git commit -m "fix: a"'; } | run none 'same session again -> no repeat' s5 false
{ prompt "fix"; edit /p/a.ts; bash_ "npm test"; bash_ 'git -C /p commit -qm x'; } | run retro 'git -C dir commit, new session -> suggest' s6 false
{ for i in 1 2 3 4 5 6 7 8 9; do prompt "step $i"; edit "/p/f$i.py"; bash_ "ruff check f$i.py"; done
  prompt "last"; edit /p/f10.py; bash_ "pytest"; } | run retro '10 edits across turns -> suggest' s7 false
{ prompt "a"; edit /p/a.py; edit /p/b.py; edit /p/c.py; bash_ "pytest"; } | run none '3 edits, no commit -> nothing' s8 false
{ prompt "a"; edit /p/a.py; bash_ "pytest"; bash_ 'grep -n "git commit" notes.md'; } | run none 'grep "git commit" is not a commit' s9 false
{ prompt "a"; edit /p/a.py; bash_ 'git commit -am x'; } | run block 'commit but no check -> block wins, no retro' s10 false
{ prompt "a"; edit /p/a.py; bash_ 'git commit -am x'; prompt "verify"; bash_ "pytest"; } | run retro 'next stop after block -> suggest' s10 false
{ prompt "a"; edit /p/a.py; bash_ 'git commit -am x'; bash_ "pytest"; } | run retro 'stop right after block (stop_hook_active) -> suggest' s11 true
{ prompt "a"; edit /p/a.py; bash_ "pytest"; bash_ $'git add a.py\ngit commit -m x'; } | run retro 'commit on its own line -> suggest' s12 false
{ prompt "a"; edit /p/a.py; bash_ "pytest"; bash_ 'git --no-pager -c user.name=x commit -m y'; } | run retro 'git with options before commit -> suggest' s13 false
{ for i in 1 2 3 4 5 6 7 8; do prompt "s$i"; edit "/p/f$i.py"; bash_ "pytest"; done
  prompt "last"; edit /p/f9.py; bash_ "pytest"; } | run none '9 edits, no commit -> nothing (boundary)' s14 false
{ prompt "a"; edit /p/a.py; bash_ "pytest"; bash_ 'git commit -m x'; } | run none 'empty session_id -> nothing' '' false

echo "--- marker safety ---"
{ prompt "a"; edit /p/a.py; bash_ "pytest"; bash_ 'git commit -m x'; } | run retro 'session_id with ../ -> suggest' '../../evil' false
if [ -e "$CLAUDE_HOOK_STATE_DIR/retro-suggested/evil" ] && [ ! -e "$tmp/evil" ] && [ ! -e "$CLAUDE_HOOK_STATE_DIR/evil" ]; then s=PASS; else s=FAIL; fi
echo "$s" >> "$results"; echo "$s  marker for '../../evil' stays inside retro-suggested/"

pass=$(grep -c PASS "$results"); fail=$(grep -c FAIL "$results")
echo "=== $pass passed, $fail failed ==="
[ "$fail" -eq 0 ]
