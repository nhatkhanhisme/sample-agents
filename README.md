# Sample Agents

A reference harness for Claude Code projects. It has no application code. It records how the agent environment is wired, so future projects can copy the setup.

## Repo layout

| Path | Purpose |
|------|---------|
| `CLAUDE.md` | Agent context: verify command, live-hook warning, secrets rules, memory and retro conventions. |
| `.claude/settings.json` | Project-level permissions only. No secrets. |
| `.gitignore` | Excludes `.env*` (except `.env.example`), `.claude/settings.local.json`, local data (`data/`, `*.db`, `*.sqlite`, `.gitnexus/`), and Playwright MCP snapshots (`.playwright-mcp/`). |
| `hooks/` | Source of truth for the 4 global hooks. `~/.claude/hooks/*.sh` are symlinks to these files. |
| `tests/run-all.sh` | Verify command: `bash -n` on every hook, shellcheck (tests at default severity, hooks at `-S warning`; missing shellcheck fails), every suite in `tests/hooks/`, then `tests/run-all-selftest.sh`. Exits non-zero on any failure, including a suite that runs 0 tests. |
| `tests/run-all-selftest.sh` | Proves `run-all.sh` goes red on a hook syntax error, a flipped assertion and a 0-test suite (runs on temp copies). |
| `tests/hooks/` | Regression suites: `guard-tests.sh` (PreToolUse guard), `stop-hook-tests.sh` (Stop hook) and `post-edit-tests.sh` (`*.sh` case of the PostToolUse hook). |
| `githooks/pre-commit` | Runs `tests/run-all.sh` before every commit. Enable once per clone: `git config core.hooksPath githooks`. |
| `skills/` | Vendored user skills (`retro`), installed by symlink. See Credits. |
| `docs/retros/` | Session retrospectives, named `YYYY-MM-DD-<topic>.md`. |

## Global hooks

Defined in `~/.claude/settings.json`. They apply to every project.

| Event | Matcher | Script | What it does |
|-------|---------|--------|--------------|
| `PreToolUse` | `Bash` | `~/.claude/hooks/pre-tool-guard.sh` | Blocks unsafe git commands, such as bypassing hooks with `--no-verify`. |
| `PostToolUse` | `Edit\|Write\|MultiEdit` | `~/.claude/hooks/post-edit-check.sh` | Runs typecheck/lint on the edited file. For `*.sh`: `bash -n`, plus `shellcheck -S warning` if installed. |
| `PreCompact` | (all) | `~/.claude/hooks/pre-compact-summary.sh` | Saves a session snapshot to memory before context compaction. |
| `Stop` | (all) | `~/.claude/hooks/stop-verify-reminder.sh` | Blocks once if code was edited this turn with no test/lint/typecheck/build run. After a non-trivial session (≥ 1 git commit or ≥ 10 edits), shows the user a one-time, non-blocking suggestion to run `/retro`. It never runs `/retro` itself. |

Plugins add more hooks: `SessionStart` (Superpowers, caveman) and `UserPromptSubmit` (caveman).

The guard checks only the git commands that actually run. It ignores heredoc bodies and quoted text, but it re-checks `eval`, `sh|bash|zsh -c "..."` and `"$(...)"`. Regression suite: `tests/hooks/guard-tests.sh`.

Stop hook notes:
- The "already suggested" marker is `~/.local/state/claude-hooks/retro-suggested/<session_id>` (override with `CLAUDE_HOOK_STATE_DIR`). Markers are never pruned.
- It reads the whole transcript on every stop, so very long sessions pay a parse cost.
- A resumed session with a new id but the old history can get the suggestion again.
- A `git commit` that failed still counts as a commit.

### Install the hooks

The scripts in `hooks/` are meant to be the live global hooks, with `~/.claude/hooks/*.sh` symlinked to them. Edit them here, run the tests, then commit. They need `jq` and `git`.

1. Back up any existing scripts in `~/.claude/hooks/`.
2. Symlink the scripts, so `~/.claude/hooks/` follows this repo. Run this from the repo root:
   ```bash
   mkdir -p ~/.claude/hooks
   for f in hooks/*.sh; do ln -sf "$PWD/$f" ~/.claude/hooks/; done
   ```
   Or copy them instead, if the global hooks should not change when the repo does:
   ```bash
   install -m 755 hooks/*.sh ~/.claude/hooks/
   ```
3. Merge this block into `~/.claude/settings.json`:
   ```json
   {
     "hooks": {
       "PreToolUse": [
         { "matcher": "Bash", "hooks": [{ "type": "command", "command": "bash \"$HOME/.claude/hooks/pre-tool-guard.sh\"", "timeout": 10, "statusMessage": "Checking git safety rules..." }] }
       ],
       "PostToolUse": [
         { "matcher": "Edit|Write|MultiEdit", "hooks": [{ "type": "command", "command": "bash \"$HOME/.claude/hooks/post-edit-check.sh\"", "timeout": 90, "statusMessage": "Running typecheck/lint on edited file..." }] }
       ],
       "PreCompact": [
         { "hooks": [{ "type": "command", "command": "bash \"$HOME/.claude/hooks/pre-compact-summary.sh\"", "timeout": 30, "statusMessage": "Saving session snapshot to memory..." }] }
       ],
       "Stop": [
         { "hooks": [{ "type": "command", "command": "bash \"$HOME/.claude/hooks/stop-verify-reminder.sh\"", "timeout": 15 }] }
       ]
     }
   }
   ```
4. Verify: run `tests/run-all.sh`, then check that `/hooks` in Claude Code lists all 4 hooks.

### Install the skills

`skills/retro/` is meant to be the live `/retro` skill: `~/.agents/skills/retro` is a symlink to it, and `~/.claude/skills/retro` points at `~/.agents/skills/retro`. Edit it here, then commit. `/retro` also needs the `writing-for-agents` skill (see Credits), which this repo does not vendor.

1. Back up any existing `~/.agents/skills/retro` (move it aside; `ln -s` will not replace a directory).
2. Symlink it. Run this from the repo root:
   ```bash
   mkdir -p ~/.agents/skills ~/.claude/skills
   ln -s "$PWD/skills/retro" ~/.agents/skills/retro
   [ -e ~/.claude/skills/retro ] || ln -s ../../.agents/skills/retro ~/.claude/skills/retro
   ```
3. Verify: `readlink -f ~/.claude/skills/retro` prints this repo's `skills/retro`, and `claude -p -- "/retro"` starts the retro (its first step loads `writing-for-agents`).

## Global rules and agents

- **`~/.claude/CLAUDE.md` execution limits:** bug fix ≤ 50 changed lines, one fix = one commit; feature ≤ 300 lines per session; files ≤ 500 lines; ask before exceeding a limit.
- **`~/.claude/agents/sonnet-reviewer.md`:** a read-only reviewer on Sonnet. It reviews a plan or diff for correctness, security and scope, and returns findings ranked by severity with a verdict (`ship | fix first | rethink`).
  - Its tools are limited to `Read, Grep, Glob`. It doesn't use `permissionMode: plan`, because Claude Code ignores that setting when the parent session runs in auto, acceptEdits or bypass mode.
  - Pass it the original request and the diff or plan.
  - A new agent file is picked up later in a running session; use `claude -p` to test it immediately.
  - Gotcha: with `claude -p --allowedTools ...`, put the prompt after `--` (for example `claude -p --allowedTools Read Grep -- "review this"`). Otherwise the variadic `--allowedTools` swallows the prompt.

## Superpowers skills

Superpowers loads through synced plugins, not `installed_plugins.json`. It adds process skills that the agent invokes before acting:

- `brainstorming`, `writing-plans`, `executing-plans`, `subagent-driven-development`
- `test-driven-development`, `systematic-debugging`, `verification-before-completion`
- `requesting-code-review`, `receiving-code-review`, `finishing-a-development-branch`
- `dispatching-parallel-agents`, `using-git-worktrees`, `writing-skills`, `diagnosing-superpowers`

Other skill sets in use:

- **GitNexus** (`gitnexus-*`): code-graph exploration, impact analysis, planning, review.
- **caveman**: terse output mode.
- **`/retro`**: vendored in `skills/retro/`. It sets `disable-model-invocation: true`, so only the user can start it.

## MCP servers

| Server | Scope | Use |
|--------|-------|-----|
| `github` | User scope (`~/.claude.json`), HTTP with a static `Authorization` header | Issues, PRs, code search. |
| `gitnexus` | User scope (`~/.claude.json`), stdio | Code knowledge graph: query, impact, trace, rename. |
| `context7` | Plugin `context7@claude-plugins-official` (user scope), HTTP, OAuth | Up-to-date library docs: `resolve-library-id`, `query-docs`. |
| `firecrawl` | User scope, HTTP `https://mcp.firecrawl.dev/v2/mcp-oauth`, OAuth | Web search, scrape, parse. Fetched pages go to Firecrawl. |
| `sentry` | User scope, HTTP `https://mcp.sentry.dev/mcp`, OAuth | Sentry issues and events. It can be limited with `/mcp/<org>/<project>`. |
| `playwright` | Synced plugin, stdio (`npx @playwright/mcp@latest`) | Browser automation. It writes snapshots to `.playwright-mcp/` in the working directory. |
| Supabase | claude.ai connector (not a local server) | Projects, SQL, migrations, logs. |

OAuth servers show "Needs authentication" until you sign in: run `/mcp`, pick the server, and choose Authenticate. No keys are stored for them.

## Setup checklist

- [ ] `.claude/settings.json` with project permissions only; `.gitignore` for secrets and local data
- [ ] Hooks from `hooks/` symlinked into `~/.claude/hooks` and registered in `~/.claude/settings.json`
- [ ] `git config core.hooksPath githooks`, then `tests/run-all.sh` passes
- [ ] `sonnet-reviewer` agent in `~/.claude/agents/`, checked with a real review from `claude -p`
- [ ] `/retro` skill symlinked; `writing-for-agents` installed
- [ ] OAuth MCP servers signed in via `/mcp`

Tools considered and skipped:

| Tool | Reason |
|------|--------|
| Ruflo / Claude-Flow | Superpowers stays the workflow layer. A full `init` adds 27 hooks, background workers, about 98 agents and `CLAUDE.md` edits, overlapping Superpowers and the global hooks, and the docs give no uninstall. |
| Graphify | GitNexus already provides the code graph. Graphify also adds PreToolUse hooks on Read/Grep. |
| CodeRabbit (CLI + plugin) | `/code-review` and `sonnet-reviewer` cover review. CodeRabbit needs an account and sends code to its servers. |
| Chrome DevTools MCP | Playwright and Claude in Chrome already cover the browser. Usage statistics are on by default. |
| Gemini MCP | Not installed, by decision. |

If an MCP server times out at session start ("tools fetch failed — Request timed out") but connects later, raise `MCP_TIMEOUT`.

## Memory conventions

- Location: `~/.claude/projects/<encoded-repo-path>/memory/` (Claude Code's auto-memory folder for this repo).
- One fact per file, with frontmatter `name`, `description`, and `metadata.type` (`user | feedback | project | reference`).
- `feedback` and `project` memories add **Why:** and **How to apply:** lines.
- Link related memories with `[[name]]`.
- `MEMORY.md` is the index: one line per memory, no content.
- Never store secrets, or anything the repo or git history already records.

## Credits

- `skills/retro/` is adapted from [mattpocock/skills](https://github.com/mattpocock/skills) (`skills/engineering/retro`), MIT © 2026 Matt Pocock. See `skills/retro/LICENSE` and `skills/retro/NOTICE.md` for the local changes.
- `/retro` depends on `writing-for-agents` from the same repository (`skills/productivity/writing-for-agents`), which is not vendored here.
- The idea of a single "harness" CLAUDE.md was inspired by [anothervibecoder-s/claudecode-harness](https://github.com/anothervibecoder-s/claudecode-harness). No text from it is included.

## License

MIT © 2026 Nhat Khanh Ho, see `LICENSE`. `skills/retro/` keeps its own MIT license (© 2026 Matt Pocock) in `skills/retro/LICENSE`.
