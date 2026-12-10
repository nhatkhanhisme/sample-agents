#!/usr/bin/env bash
# PreToolUse hook (matcher: Bash)
# Blocks destructive git commands and commits that would include .env files.
# Exit 2 blocks the tool call; stderr is shown to Claude as the reason.
# Requires: jq, git. Fails open (exit 0) if jq is missing or input is unreadable.

command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)
[ -n "$cmd" ] || exit 0

# Only inspect commands that invoke git.
printf '%s' "$cmd" | grep -Eq '(^|[^[:alnum:]_./-])git([[:space:]]|$)' || exit 0

block() {
  printf 'BLOCKED by ~/.claude/hooks/pre-tool-guard.sh: %s\n' "$1" >&2
  printf 'If this is really intended, ask the user to run it themselves.\n' >&2
  exit 2
}
m() { printf '%s' "$cmd" | grep -Eq -- "$1"; }

# Split the command into simple commands: drop heredoc bodies, honor quotes, split on ; & | ( ) ` newline.
# Print only commands that run git (after VAR=x / sudo / { prefixes), one per line, from "git" on.
# Whitespace inside a quoted token becomes \037, so quoted text never matches as a separate flag.
# Code that still runs is queued and scanned again: eval args, "sh|bash|zsh -c STRING", and "$(...)" in double quotes.
split_git() { LC_ALL=C awk '
function fl() { if (t != "" || q) k[++n] = t; t = ""; q = 0 }
function es(  i, j, o, v) { fl()
  for (i = 1; i <= n && k[i] ~ /^([A-Za-z_][A-Za-z0-9_]*=.*|\{|!|then|do|else|if|while|until|time|sudo|command|env|exec|nohup)$/; i++) ;
  if (i <= n && k[i] ~ /(^|\/)git$/) { o = "git"; for (j = i + 1; j <= n; j++) { v = k[j]; gsub(/[ \t\n]/, "\037", v); o = o " " v }; print o }
  else if (i <= n && k[i] == "eval") { o = ""; for (j = i + 1; j <= n; j++) o = o " " k[j]; Q[++nq] = o }
  else if (i <= n && k[i] ~ /(^|\/)(ba|z|da|k)?sh$/) { for (j = i + 1; j < n; j++) if (k[j] ~ /^-[a-z]*c[a-z]*$/) { Q[++nq] = k[j + 1]; break } }
  n = 0 }
{ s = s $0 "\n" }
END { Q[nq = 1] = s; for (qi = 1; qi <= nq; qi++) scan(Q[qi] "\n") }
function scan(s,  L, p, c, d, x, e, ln, dp) { L = length(s); st = 0; nh = 0; t = ""; q = 0; n = 0
  for (p = 1; p <= L; p++) { c = substr(s, p, 1)
    if (st == 1) { if (c == "\047") st = 0; else t = t c; continue }
    if (st == 2) { if (c == "$" && substr(s, p + 1, 1) == "(") {  # "$(...)": queue the inner command
        dp = 1; for (x = p + 2; x <= L && dp; x++) { c = substr(s, x, 1); dp += (c == "(") - (c == ")") }
        Q[++nq] = substr(s, p + 2, x - p - 3); p = x - 1; continue }
      if (c == "\\" && substr(s, p + 1, 1) ~ /["\\$`]/) c = substr(s, ++p, 1)
      else if (c == "\"") { st = 0; continue }
      t = t c; continue }
    if (c == "\\") { c = substr(s, ++p, 1); if (c != "\n") t = t c; continue }
    if (c == "\047" || c == "\"") { st = (c == "\"") + 1; q = 1; continue }
    if (substr(s, p, 3) == "<<<") { fl(); p += 2; continue }
    if (substr(s, p, 2) == "<<") { fl(); p += 2; if (substr(s, p, 1) == "-") p++
      while (substr(s, p, 1) ~ /[ \t]/) p++
      d = ""; for (; p <= L && substr(s, p, 1) !~ /[ \t\n;&|<>()]/; p++) if (substr(s, p, 1) !~ /[\047"\\]/) d = d substr(s, p, 1)
      h[++nh] = d; p--; continue }
    if (c == " " || c == "\t") { fl(); continue }
    if (c ~ /[;&|()`\n]/) { es()
      if (c == "\n") { for (x = 1; x <= nh; x++) while (p < L) { e = index(substr(s, p + 1), "\n")
          ln = substr(s, p + 1, e - 1); p += e; sub(/^\t+/, "", ln); if (ln == h[x]) break }
        nh = 0 }
      continue }
    t = t c }
  es() }'; }

segments=$(printf '%s' "$cmd" | split_git)
while IFS= read -r cmd; do  # every check below runs once per git command, not on the raw string
[ -n "$cmd" ] || continue

# --- Destructive git operations ---
m 'git[[:space:]]+push([[:space:]].*)?[[:space:]](-f|--force)([[:space:]]|$)' && block "force push (use --force-with-lease only with user approval)"
m 'git[[:space:]]+push([[:space:]].*)?[[:space:]]\+[^[:space:]]+' && block "force push via +refspec"
m 'git[[:space:]]+reset([[:space:]].*)?[[:space:]]--hard' && block "git reset --hard discards work"
m 'git[[:space:]]+clean([[:space:]].*)?[[:space:]]-[a-zA-Z]*f' && block "git clean -f deletes untracked files"
m 'git[[:space:]]+branch([[:space:]].*)?[[:space:]]-D([[:space:]]|$)' && block "git branch -D force-deletes a branch"
m 'git[[:space:]]+checkout([[:space:]].*)?[[:space:]](--[[:space:]]+)?\.([[:space:]]|$)' && block "git checkout . discards all working-tree changes"
if m 'git[[:space:]]+restore([[:space:]].*)?[[:space:]]\.([[:space:]]|$)'; then
  # "git restore --staged ." only unstages; allow it unless --worktree/-W is also given.
  if ! m '--staged' || m '(--worktree|[[:space:]]-W([[:space:]]|$))'; then
    block "git restore . discards all working-tree changes"
  fi
fi
m 'git[[:space:]]+stash[[:space:]]+(drop|clear)' && block "git stash drop/clear loses stashed work"
m 'git[[:space:]]+(filter-branch|filter-repo)' && block "history rewrite"
m '(^|[[:space:]])--no-verify([[:space:]]|$)' && block "--no-verify bypasses git hooks"

# --- .env protection ---
env_re='(^|/)\.env(\.[^/[:space:]]+)?$'
allow_re='\.env\.(example|sample|template|dist|defaults)$'
envfiles() { grep -E "$env_re" | grep -Ev "$allow_re"; }
ingit() { [ -n "$cwd" ] && cd "$cwd" 2>/dev/null && git rev-parse --git-dir >/dev/null 2>&1; }

if m 'git[[:space:]]+add([[:space:]]|$)'; then
  hits=$(printf '%s' "$cmd" | tr -s ' \t' '\n\n' | tr -d "\"'" | envfiles)
  [ -n "$hits" ] && block "staging a .env file: $hits"
  if m 'git[[:space:]]+add([[:space:]].*)?[[:space:]](-A|--all|\.|-u|--update)([[:space:]]|$)' && ingit; then
    hits=$(git status --porcelain --untracked-files=all 2>/dev/null | cut -c4- | sed 's/.* -> //' | envfiles)
    [ -n "$hits" ] && block "broad 'git add' would stage .env file(s): $(echo $hits)"
  fi
fi

if m 'git[[:space:]]+commit([[:space:]]|$)' && ingit; then
  hits=$(git diff --cached --name-only 2>/dev/null | envfiles)
  [ -n "$hits" ] && block ".env file(s) staged for commit: $(echo $hits). Unstage with: git restore --staged <file>"
  if m 'git[[:space:]]+commit([[:space:]].*)?[[:space:]](-a|--all|-[a-zA-Z]*a[a-zA-Z]*)([[:space:]]|$)'; then
    hits=$(git diff --name-only 2>/dev/null | envfiles)
    [ -n "$hits" ] && block "'git commit -a' would include modified .env file(s): $(echo $hits)"
  fi
fi
done <<< "$segments"

exit 0
