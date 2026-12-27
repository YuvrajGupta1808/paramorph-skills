# paramorph-skills

Claude Code skills for every Paramorph repo. How they reach the other repos is in the [plan for the skills](https://github.com/YuvrajGupta1808/paramorph-studio/issues/52) in paramorph-studio.

| Skill | What it does |
| --- | --- |
| [`pre-commit`](skills/pre-commit/SKILL.md) | Checks a branch against the Dev Bible before it is pushed, and marks it as checked |
| [`review-plan`](skills/review-plan/SKILL.md) | Checks a plan before any code is written, in an agent of its own, and reports what has to change |

## The parts of `pre-commit`

| File in `skills/pre-commit/` | Job |
| --- | --- |
| `SKILL.md` | The points that Claude reads the change for |
| `check-added-lines.awk` | Finds what a script can judge in the lines that a change adds |
| `check-dev-bible.sh` | Runs that on a commit or a branch, finds `.env` files, and keeps the marks |
| `hooks/pre-commit` | Git hook: refuses a commit with such a finding. It leaves out a merge, a cherry-pick and a revert |
| `hooks/pre-push` | Git hook: refuses a branch with a commit that no remote has and no mark covers. A merge commit needs no mark of its own |
| `run-hook.sh` | What the two hooks share |
| `settings.json` | What `.claude/settings.json` of each repo holds, so that a session runs `switch-on.sh` when it starts |
| `switch-on.sh` | Copies the hooks from `origin/develop` and switches them on for the session |

- Git runs a copy of the hooks, never the files of the branch that is checked out. Otherwise a branch from a fork could bring hooks of its own. The copy lies in `dev-bible-hooks` in the git directory that all worktrees share. It comes from `refs/remotes/origin/develop`, so it is as new as the last fetch before the session started.
- `switch-on.sh` sets `core.hooksPath` for the shells of the session only. It runs at each start, also after a resume and a compaction.
- When `origin/develop` has no such skill or the copy fails, the session starts with one line `WARNING` and without the hooks. A resumed session keeps the copy that it had.
- The setting counts in every repo that the session touches. The hooks check only one whose own `origin/develop` has `.claude/skills/pre-commit`, so not the temporary repo of a test. Each hook ends by running the hook of the same name in the repo's own `.git/hooks`. Git runs no other hook from there while the setting is on.
- What stays open: Claude Code reads `.claude/settings.json` from the branch that is checked out, also in a session that already runs. A foreign branch can run code through its own settings there, and this skill cannot prevent that.
- A mark is the content of a commit, as the ID of its tree. It covers that commit and all below it. It stands in `dev-bible-checked` in the git directory, one file for each worktree and submodule, so it is never committed.
- When the check itself breaks, the hook prints `WARNING` and lets git go on.

## Working on a skill

Each skill is a folder `skills/<name>/` with a `SKILL.md` and the files it needs. The scripts run with bash 3.2, the version of macOS, and with the awk of macOS and of Linux. The repo has no dependencies.

```bash
npm run lint    # ShellCheck, or only bash's syntax check where ShellCheck is not installed
npm test        # every test, with real git in temporary repos
npm run build   # checks that each skill can be copied and loaded
```
