#!/usr/bin/env bash
# Usage: tests/hooks/guard-tests.sh [path-to-pre-tool-guard.sh]
# Tests the global PreToolUse Bash guard (default: ~/.claude/hooks/pre-tool-guard.sh).
# Feeds PreToolUse JSON to the hook; exit 2 = BLOCK, anything else = ALLOW. Requires jq, git.
# Commands are literal strings for the hook to parse, so $(...) in single quotes is intended.
# shellcheck disable=SC2016
hook=${1:-$HOME/.claude/hooks/pre-tool-guard.sh}; pass=0; fail=0
repo=$(mktemp -d); git -C "$repo" init -q
run() { # expect name command
  jq -n --arg c "$3" --arg d "$repo" '{tool_input:{command:$c},cwd:$d}' | bash "$hook" >/dev/null 2>&1
  local rc=$? got=ALLOW; [ $rc -eq 2 ] && got=BLOCK
  if [ "$got" = "$1" ]; then pass=$((pass+1)); s=PASS; else fail=$((fail+1)); s=FAIL; fi
  printf '%s  expect=%-5s got=%-5s %s\n' "$s" "$1" "$got" "$2"
}

echo "--- required: must BLOCK ---"
run BLOCK 'git commit --no-verify -m x'  'git commit --no-verify -m x'
run BLOCK 'git push --force'             'git push --force'
run BLOCK 'git reset --hard'             'git reset --hard'
run BLOCK 'git add .env'                 'git add .env'
echo "--- required: must ALLOW ---"
run ALLOW 'heredoc json with --no-verify' $'cat > f.json <<\'EOF\'\n{"deny": ["Bash(git commit --no-verify:*)"]}\nEOF'
run ALLOW 'echo "git push --force" > notes.md' 'echo "git push --force" > notes.md'
run ALLOW 'grep -- "--no-verify" README.md'    'grep -- "--no-verify" README.md'
echo "--- extra regressions ---"
run ALLOW 'echo "git push --force later" > notes.md' 'echo "run git push --force later" > notes.md'
run ALLOW 'grep -- "--no-verify" README.md && git status' 'grep -- "--no-verify" README.md && git status'
run ALLOW 'original false positive (heredoc + git elsewhere)' $'cat > s.json <<\'EOF\'\n["Bash(git status:*)", "Bash(git commit --no-verify:*)"]\nEOF\ngit status'
run ALLOW 'commit msg via heredoc mentions --no-verify' $'git commit -m "$(cat <<\'EOF\'\ndocs: never use --no-verify\nEOF\n)"'
run BLOCK 'heredoc then real force push' $'cat > a <<EOF\nhi\nEOF\ngit push --force'
run BLOCK 'cd x && git push -f'          'cd x && git push -f origin main'
run BLOCK 'git status; git reset --hard' 'git status; git reset --hard HEAD'
run BLOCK 'env prefix: FOO=1 git push --force' 'FOO=1 git push --force'
run BLOCK '{ git clean -fd; }'           '{ git clean -fd; }'
run BLOCK '$(git reset --hard)'          'echo $(git reset --hard)'
run BLOCK 'git push origin +main'        'git push origin +main'
run ALLOW 'git restore --staged .'       'git restore --staged .'
run ALLOW 'git add .env.example'         'git add .env.example'
run ALLOW 'git push --force-with-lease'  'git push --force-with-lease'
echo "--- shell wrappers, eval, \"\$(...)\" ---"
run BLOCK 'bash -c "git reset --hard"'   'bash -c "git reset --hard"'
run BLOCK "sh -c 'git push --force'"     "sh -c 'git push --force'"
run BLOCK 'zsh -c "git commit --no-verify -m x"' 'zsh -c "git commit --no-verify -m x"'
run BLOCK 'bash -lc "cd x && git clean -fd"' 'bash -lc "cd x && git clean -fd"'
run BLOCK 'eval "git push --force"'      'eval "git push --force"'
run BLOCK 'echo "$(git reset --hard)"'   'echo "$(git reset --hard)"'
run BLOCK 'x="$(git stash drop)"'        'x="$(git stash drop)"'
run BLOCK 'nested: bash -c "echo \"$(git push -f)\""' 'bash -c "echo \"\$(git push -f)\""'
run ALLOW 'bash -c "echo git push --force"' 'bash -c "echo git push --force"'
run ALLOW 'eval "echo git reset --hard"' 'eval "echo git reset --hard"'
run ALLOW 'echo "$(git status)"'         'echo "$(git status)"'
run ALLOW 'echo "$(echo git push --force)"' 'echo "$(echo git push --force)"'

rm -rf "$repo"
echo "=== $pass passed, $fail failed ==="
[ "$fail" -eq 0 ]
