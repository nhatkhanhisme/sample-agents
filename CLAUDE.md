# Sample Agents

A reference harness for Claude Code: global hooks, their tests, a vendored `/retro` skill, and notes on how the agent environment is wired. There is no application code. `README.md` maps the repo and explains each piece.

## Verify

Run `tests/run-all.sh` before claiming any change works. It syntax-checks the hooks, runs shellcheck, every suite in `tests/hooks/`, and a self-test proving the script goes red on known breakages.
Enable the pre-commit hook once per clone: `git config core.hooksPath githooks`.

## Hooks are live

`hooks/*.sh` are meant to be symlinked into `~/.claude/hooks/`, so an edit here changes every Claude Code session on the machine at once. Run `tests/run-all.sh` after every hook edit, and get a review (`superpowers:requesting-code-review`, or the built-in `/code-review`) before committing a hook change.

## Secrets

- `.env` files may be read for context; mask every value in output, e.g. `sed -E 's/=.{10,}/=<redacted>/g'`.
- Commit no `.env` files, credentials, tokens, or local data folders. `.gitignore` covers the common ones.
- Keep machine-specific paths, usernames and emails out of tracked files: this repo is public.

## Memory and retros

- Project memory lives in Claude Code's auto-memory folder for this repo (`~/.claude/projects/<encoded-repo-path>/memory/`). One fact per file, frontmatter `name`, `description`, `metadata.type` (`user | feedback | project | reference`); `feedback` and `project` notes add **Why:** and **How to apply:** lines; link related notes with `[[name]]`. `MEMORY.md` is a one-line-per-note index.
- Store only durable facts: preferences, decisions, gotchas. Leave out secrets and anything git already records.
- After a non-trivial session, run `/retro`; it writes `docs/retros/YYYY-MM-DD-<topic>.md`. At the start of a session, read the newest file in `docs/retros/`.
