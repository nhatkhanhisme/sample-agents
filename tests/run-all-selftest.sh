#!/usr/bin/env bash
# Proves tests/run-all.sh goes red on known breakages, so a "pass" can be trusted.
# Each case copies hooks/, tests/, githooks/ to a temp dir, breaks one thing, and runs
# the copy's run-all.sh with RUN_ALL_NESTED_SELFTEST_COPY=1 (no recursion).
# Expect: clean copy exits 0; every broken copy exits non-zero AND prints its expected FAIL marker.
set -u
# Under `git commit`, git exports these; keep them out of the temp copies' git calls.
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
pass=0; fail=0

check() { # expect(green|red) name breakage-command [marker that must appear in red output]
  local c="$tmp/copy" code got
  rm -rf "$c"; mkdir -p "$c"
  cp -r "$root/hooks" "$root/tests" "$c/"
  [ -d "$root/githooks" ] && cp -r "$root/githooks" "$c/"
  (cd "$c" && eval "$3")
  RUN_ALL_NESTED_SELFTEST_COPY=1 bash "$c/tests/run-all.sh" >"$tmp/out" 2>&1
  code=$?
  got=green; [ "$code" -ne 0 ] && got=red
  # Red must be red for the intended reason, not any unrelated failure.
  if [ "$got" = red ] && [ -n "${4:-}" ] && ! grep -qF -- "$4" "$tmp/out"; then got="red(no marker: $4)"; fi
  if [ "$got" = "$1" ]; then pass=$((pass+1)); s=PASS; else fail=$((fail+1)); s=FAIL; fi
  printf '%s  expect=%-5s got=%-5s %s\n' "$s" "$1" "$got" "$2"
  [ "$s" = FAIL ] && sed 's/^/      /' "$tmp/out"
  return 0
}

check green 'clean copy'                 ':'
check red   'syntax error in a hook'     "set -- hooks/*.sh; [ -f \"\$1\" ] && printf 'if then\n' >> \"\$1\"" 'FAIL: bash -n hooks/'
check red   'flipped assertion in suite' "sed -i \"0,/run BLOCK 'git push --force'/s//run ALLOW 'git push --force'/\" tests/hooks/guard-tests.sh" 'FAIL: tests/hooks/guard-tests.sh exit'
check red   'suite that runs 0 tests'    "printf '#!/usr/bin/env bash\necho \"=== 0 passed, 0 failed ===\"\n' > tests/hooks/stop-hook-tests.sh" 'reported no passing tests'

echo "=== $pass passed, $fail failed ==="
[ "$fail" -eq 0 ]
