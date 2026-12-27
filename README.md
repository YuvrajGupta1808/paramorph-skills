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
| `hooks/pre-push` | Git hook: refuses a branch whose newest own commit has no mark. A merge needs none |
| `run-hook.sh` | What the two hooks share |

- Git runs the hooks when `core.hooksPath` is `.claude/skills/pre-commit/hooks`. Each one ends by running the hook of the same name in the repo's own `.git/hooks`. Git runs no other hook from there while that setting is on.
- A mark is the content of a commit, as the ID of its tree. It stands in `dev-bible-checked` in the git directory, one file for each worktree and submodule, so it is never committed.
- When the check itself breaks, the hook prints `WARNING` and lets git go on.

## Working on a skill

Each skill is a folder `skills/<name>/` with a `SKILL.md` and the files it needs. The scripts run with bash 3.2, the version of macOS, and with the awk of macOS and of Linux. The repo has no dependencies.

```bash
npm run lint    # ShellCheck, or only bash's syntax check where ShellCheck is not installed
npm test        # every test, with real git in temporary repos
npm run build   # checks that each skill can be copied and loaded
```
