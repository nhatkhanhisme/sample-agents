#!/usr/bin/env bash
# Verify command for this repo: tests/run-all.sh
# 1. bash -n on every hooks/*.sh (syntax check)
# 2. shellcheck on tests + git hooks (default severity) and hooks/*.sh (-S warning); missing shellcheck = FAIL
# 3. every tests/hooks/*-tests.sh suite, run against the hooks in THIS repo
# 4. tests/run-all-selftest.sh: proves this script exits non-zero on known breakages
# Exits non-zero if any step fails. Each step's exit status is checked directly
# (no pipes, no `local x=$?`), so a failure cannot be swallowed.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root" || exit 1
failed=0
fail() { echo "FAIL: $*"; failed=$((failed+1)); }

echo "=== bash -n hooks/*.sh ==="
n=0
for f in hooks/*.sh; do
  [ -e "$f" ] || continue
  n=$((n+1))
  if bash -n "$f"; then echo "ok   $f"; else fail "bash -n $f"; fi
done
[ "$n" -gt 0 ] || fail "no hooks/*.sh found"

echo "=== shellcheck ==="
if command -v shellcheck >/dev/null 2>&1; then
  targets=(tests/*.sh tests/hooks/*.sh)
  [ -e githooks/pre-commit ] && targets+=(githooks/pre-commit)
  if shellcheck "${targets[@]}"; then echo "ok   ${targets[*]}"; else fail "shellcheck (tests)"; fi
  # Hooks: warning level, the same bar post-edit-check.sh applies to *.sh edits.
  if shellcheck -S warning hooks/*.sh; then echo "ok   hooks/*.sh (-S warning)"; else fail "shellcheck (hooks)"; fi
else
  fail "shellcheck not installed (install shellcheck: https://github.com/koalaman/shellcheck#installing)"
fi

echo "=== test suites ==="
for t in tests/hooks/*-tests.sh; do
  [ -e "$t" ] || continue
  case "$t" in
    */guard-tests.sh) hook=hooks/pre-tool-guard.sh ;;
    */stop-hook-tests.sh) hook=hooks/stop-verify-reminder.sh ;;
    */post-edit-tests.sh) hook=hooks/post-edit-check.sh ;;
    *) hook="" ;;
  esac
  echo "--- $t ${hook:+($hook)}"
  out=$(bash "$t" ${hook:+"$root/$hook"} 2>&1)
  code=$?
  printf '%s\n' "$out" | grep -E '^(FAIL|===)' || true
  # A suite that ran nothing is a broken suite, not a passing one.
  if [ "$code" -ne 0 ]; then fail "$t exit $code"
  elif ! printf '%s\n' "$out" | grep -qE '=== [1-9][0-9]* passed, 0 failed ==='; then fail "$t reported no passing tests"
  fi
done

echo "=== self-test: run-all.sh must fail on broken copies ==="
# The self-test runs this script on temp copies; RUN_ALL_NESTED_SELFTEST_COPY stops the recursion.
if [ -n "${RUN_ALL_NESTED_SELFTEST_COPY:-}" ]; then echo "skip (nested run)"
elif bash tests/run-all-selftest.sh; then :
else fail "tests/run-all-selftest.sh"
fi

echo
if [ "$failed" -ne 0 ]; then echo "run-all: $failed step(s) FAILED"; exit 1; fi
echo "run-all: all passed"
