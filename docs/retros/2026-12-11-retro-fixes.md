# Retro: applying retro fixes 1-4 (2026-12-10/11)

Commits: 2c91ac7 (run-all, pre-commit, *.sh post-edit check), ae680cb (docs). Not pushed.
Verify: `tests/run-all.sh` = guard 33/33, post-edit 4/4, stop 20/20; shellcheck SKIPPED (not installed).

## Findings (most severe first)

1. **High: shellcheck is a silent no-op.** Not installed. `run-all.sh` prints `SKIP` and exits 0, so the pre-commit hook passes with no lint. Fix: install shellcheck; then make a missing shellcheck a FAIL in `run-all.sh`.
2. **High: the `*.sh` post-edit check will be noisy once shellcheck exists.** It runs on every `.sh` edit in every project at default severity, so info-level findings (SC2086) exit 2 and block. No reviewer ran on this diff before commit. Fix: `shellcheck -S warning` in `hooks/post-edit-check.sh`; change the SC2086 fixture in `post-edit-tests.sh` to a warning-level one (e.g. SC2034); run `sonnet-reviewer` on hook diffs before commit.
3. **Medium: the "run-all can fail" proof is ad hoc.** It lived in a scratch shell; the first "empty suite" attempt silently did nothing and was caught only by reading output. Fix: `tests/run-all-selftest.sh` with the 3 breakages (syntax error, flipped assertion, 0-pass suite) on a temp copy, wired into `run-all.sh`.
4. **Medium: Retro Habit / Continuity lines in CLAUDE.md §8 were no-ops.** `docs/retros/` held only `.gitkeep`; `/retro` presents findings but writes no file. Fix: this file; either have `/retro` write here or drop the two lines.
5. **Low: CLAUDE.md §3 caches the environment.** The parenthetical restates what `run-all.sh` and README already say. Fix: trim to `**Verify:** tests/run-all.sh (enable pre-commit: git config core.hooksPath githooks)`.

Status: fixes 1-5 applied 2026-12-11 (fix 4 = new step 4 in the retro skill, now vendored as `skills/retro/SKILL.md`). Reviewer (sonnet-reviewer) verdict on the hook diff: ship; its #1-#4 applied, #5 (file-level SC2016 disable) kept by request.
