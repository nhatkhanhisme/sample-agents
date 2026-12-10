#!/usr/bin/env bash
# PostToolUse hook (matcher: Edit|Write|MultiEdit)
# Runs fast, project-local checks on the edited file:
#   *.ts/*.tsx/*.mts/*.cts -> tsc --noEmit (project) + eslint (file)
#   *.js/*.jsx/*.mjs/*.cjs -> eslint (file)
#   *.py                   -> ruff check (file)
#   *.sh                   -> bash -n (file) + shellcheck -S warning (file, if installed)
# Uses only binaries already installed in the project (node_modules/.bin, .venv) or on PATH (ruff).
# Never downloads packages. Skips silently when no tool/config is found or a check times out.
# Exit 2 feeds the failure output back to Claude; the edit itself is never undone.

command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
f=$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
[ -n "$f" ] && [ -f "$f" ] || exit 0

dir=$(cd "$(dirname "$f")" && pwd)
root=$(cd "$dir" && git rev-parse --show-toplevel 2>/dev/null) || root=$dir

# Walk up from the file's directory to the repo root, looking for any of the given names.
find_up() {
  local d=$dir n
  while :; do
    for n in "$@"; do [ -e "$d/$n" ] && { printf '%s\n' "$d"; return 0; }; done
    [ "$d" = "$root" ] || [ "$d" = "/" ] && return 1
    d=$(dirname "$d")
  done
}

report=""; rc=0
run() { # run <workdir> <cmd...>
  local wd=$1; shift
  local out code
  out=$(cd "$wd" && timeout 75 "$@" 2>&1); code=$?
  if [ $code -ne 0 ] && [ $code -ne 124 ]; then
    report+="\$ (cd $wd && $*)"$'\n'"$(printf '%s\n' "$out" | tail -40)"$'\n\n'
    rc=2
  fi
}

case "$f" in
  *.ts|*.tsx|*.mts|*.cts|*.js|*.jsx|*.mjs|*.cjs)
    pkg=$(find_up package.json) || pkg=""
    if [ -n "$pkg" ]; then
      case "$f" in *.ts|*.tsx|*.mts|*.cts)
        tsdir=$(find_up tsconfig.json) || tsdir=""
        if [ -n "$tsdir" ] && [ -x "$pkg/node_modules/.bin/tsc" ]; then
          run "$tsdir" "$pkg/node_modules/.bin/tsc" --noEmit -p "$tsdir"
        fi ;;
      esac
      if find_up eslint.config.js eslint.config.mjs eslint.config.cjs eslint.config.ts \
                 .eslintrc .eslintrc.js .eslintrc.cjs .eslintrc.json .eslintrc.yml .eslintrc.yaml >/dev/null \
         && [ -x "$pkg/node_modules/.bin/eslint" ]; then
        run "$pkg" "$pkg/node_modules/.bin/eslint" --no-warn-ignored "$f"
      fi
    fi ;;
  *.py)
    ruff=""
    venv=$(find_up .venv) && [ -x "$venv/.venv/bin/ruff" ] && ruff="$venv/.venv/bin/ruff"
    [ -z "$ruff" ] && ruff=$(command -v ruff 2>/dev/null)
    [ -n "$ruff" ] && run "$root" "$ruff" check "$f" ;;
  *.sh)
    run "$dir" bash -n "$f"
    command -v shellcheck >/dev/null 2>&1 && run "$dir" shellcheck -S warning "$f" ;;
esac

if [ $rc -ne 0 ]; then
  printf 'Post-edit checks failed for %s. Fix these before continuing:\n\n%s' "$f" "$report" >&2
  exit 2
fi
exit 0
