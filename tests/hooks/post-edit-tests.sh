#!/usr/bin/env bash
# Usage: tests/hooks/post-edit-tests.sh [path-to-post-edit-check.sh]
# Tests the *.sh case of the PostToolUse hook: exit 2 = checks failed (reported to Claude), 0 = ok.
# Requires jq.
here=$(cd "$(dirname "$0")" && pwd)
hook=${1:-$here/../../hooks/post-edit-check.sh}; pass=0; fail=0
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

run() { # expect(0|2) name file
  jq -n --arg f "$3" '{tool_input:{file_path:$f}}' | bash "$hook" >/dev/null 2>&1
  local rc=$?
  if [ "$rc" = "$1" ]; then pass=$((pass+1)); s=PASS; else fail=$((fail+1)); s=FAIL; fi
  printf '%s  expect=%s got=%s %s\n' "$s" "$1" "$rc" "$2"
}

printf '#!/usr/bin/env bash\necho ok\n' > "$tmp/good.sh"
printf '#!/usr/bin/env bash\nif then\n' > "$tmp/bad.sh"
printf 'not a shell file (if then\n' > "$tmp/notes.md"

echo "--- *.sh: bash -n ---"
run 0 'valid .sh -> ok' "$tmp/good.sh"
run 2 'syntax error .sh -> exit 2' "$tmp/bad.sh"
run 0 'non-.sh file untouched' "$tmp/notes.md"
run 0 'missing file -> ok' "$tmp/missing.sh"
if command -v shellcheck >/dev/null 2>&1; then
  echo "--- *.sh: shellcheck ---"
  printf '#!/usr/bin/env bash\nunused=1\n' > "$tmp/unused.sh"
  run 2 'warning-level finding (SC2034) -> exit 2' "$tmp/unused.sh"
  # shellcheck disable=SC2016  # literal $1 is the point of the fixture
  printf '#!/usr/bin/env bash\necho $1\n' > "$tmp/unquoted.sh"
  run 0 'info-level finding (SC2086) -> not blocked' "$tmp/unquoted.sh"
fi

echo "=== $pass passed, $fail failed ==="
[ "$fail" -eq 0 ]
