# paramorph-skills

Claude Code skills for every Paramorph repo. A skill is a folder with instructions that Claude Code, an AI coding tool, loads for one kind of task. This repo is part of [Paramorph Studio](https://github.com/YuvrajGupta1808/paramorph-studio), an open-source CAD app (a program for designing parts) for single 3D parts, and a personal project by Yuvraj Gupta.

## Why it is a separate repo

Every Paramorph repo needs the same skills. They are written once here, and paramorph-studio will copy them to the other repos.

## Status

### Works today

| Skill | What it does |
| --- | --- |
| [`pre-commit`](skills/pre-commit/SKILL.md) | Checks a branch against the coding rules in `CLAUDE.md` before it is pushed, and marks it as checked |

Its scripts are complete and tested, but no repo can use the skill yet, also not this one. Claude Code loads a skill from `.claude/skills/`, and the sync in paramorph-studio that copies it there is still to come.

### Planned

| Skill | What it will do |
| --- | --- |
| `review-plan` | Check a plan before any code is written |
| `write-plan` | Write a plan as a folder, with one file for each area that changes |

The details are in the [issue for the skills](https://github.com/YuvrajGupta1808/paramorph-studio/issues/52).

## Run and test

The commands need Node with npm, bash, git 2.38 or newer, and awk. The repo has no dependencies to install.

```bash
npm run lint    # ShellCheck, or only bash's syntax check where ShellCheck is not installed
npm test        # every test, with real git in temporary repos
npm run build   # checks that each skill can be copied and loaded
```

Each skill is a folder `skills/<name>/` with a `SKILL.md` and the files it needs. The scripts run with bash 3.2, the version of macOS, and with the awk of macOS and of Linux.

## The parts of `pre-commit`

| File in `skills/pre-commit/` | Job |
| --- | --- |
| `SKILL.md` | The points that Claude reads the change for |
| `check-added-lines.awk` | Finds what a script can judge in the lines that a change adds, and keys in the message of a commit |
| `check-dev-bible.sh` | Runs that on a commit or a branch, looks for keys and `.env` files in every single commit, and keeps the marks |
| `hooks/pre-commit` | Git hook: refuses a commit with such a finding. It leaves out a merge, a cherry-pick and a revert |
| `hooks/pre-push` | Git hook: refuses a push of a tag or straight to `develop` or `main`, and a push of any other branch that makes a key or an `.env` file public, or a commit that no mark covers. A merge needs a mark of its own only when git did not make it by itself, as after a conflict, or when it joins three or more commits |
| `run-hook.sh` | What the two hooks share |
| `settings.json` | What `.claude/settings.json` of each repo is to hold, so that a session runs `switch-on.sh` when it starts |
| `switch-on.sh` | Copies the hooks from `origin/develop` and switches them on for the session |

No repo has this setting yet. It comes with the same sync, [paramorph-studio#52](https://github.com/YuvrajGupta1808/paramorph-studio/issues/52). Once a repo has it:

- Git runs a copy of the hooks, never the files of the branch that is checked out. Otherwise a branch from a fork could bring hooks of its own. The copy lies in `dev-bible-hooks` in the git directory that all worktrees share. It comes from `refs/remotes/origin/develop`, or from `refs/remotes/origin/main` in a clone that does not have the skill on `develop`, so it is as new as the last fetch before the session started.
- `switch-on.sh` sets `core.hooksPath` for the shells of the session only. It runs at each start, also after a resume and a compaction.
- When neither `origin/develop` nor `origin/main` has the skill, or the copy fails, the session starts with one line `WARNING` and without the hooks. A resumed session keeps the copy that it had. A session that starts on a branch without the setting, such as one from before the sync, has no hooks and gives no warning. Start it on a branch that has the setting, such as `develop`, and switch branches after that.
- The setting counts in every repo that the session touches. The hooks check only one whose own `origin/develop` or `origin/main` has `.claude/skills/pre-commit`, so not the temporary repo of a test. A clone that knows neither branch, or only a `main` that does not have the skill yet, is pushed without a check and without a warning. Each hook ends by running the repo's own hook of the same name, from `.git/hooks` or from the folder that the repo has set with `core.hooksPath`. Git runs no other hook of the repo while the setting is on, such as `commit-msg`. `switch-on.sh` prints one line `WARNING` when there is one, but only for the repo in which the session starts.
- When a repo sets `core.hooksPath` to a folder in its work tree, as husky does, its own hooks come from the branch that is checked out, as they do without this skill.
- What stays open: Claude Code reads `.claude/settings.json` from the branch that is checked out, also in a session that already runs. A foreign branch can run code through its own settings there, and this skill cannot prevent that. Claude Code reads `SKILL.md` from that branch too, so a foreign branch can change what Claude looks for. The push is checked all the same, because the hooks take their script from `origin/develop`.
- What also stays open: every commit below `refs/remotes/origin/` counts as public. In a clone of a folder on the same computer, that holds branches that nobody has pushed. Such a clone has to change `origin` to GitHub before it pushes there: while `origin` is the folder, a push to GitHub by URL or through a second remote lets them through without a check. After the change, the `git fetch --prune origin` in `SKILL.md` deletes those refs, and a push before that fetch goes out without a check of those commits.
- A tool that installs git hooks can replace or delete the two hooks in the copy, because git names that folder when such a tool asks for `core.hooksPath`. Then git pushes without a check in every session of the repo. The next start of a session brings the hooks back.
- A mark is the ID of a commit. It covers that commit and all below it, also when a push ends below it, so an amend or a rebase needs a new check. Commits that `origin` has are public already and need none. A commit that only another remote has does. The marks stand in `dev-bible-checked` in the git directory, one file for each worktree and submodule, so they are never committed.
- When the check itself breaks, a commit goes on with one line `WARNING`, because it stays on the computer. A push is refused, because a key that is pushed to a public repo has leaked. The owner can push from a terminal of their own, where the hooks are off.
- To find what somebody changed in a merge, the script repeats it with `git merge-tree --write-tree`. That needs git 2.38 or newer. With an older git, a branch with a merge gets no mark and its push is refused as a broken check.
- What the script cannot see: a key in a form that it does not know, one that is split or encoded, and one in the name of a branch. `SKILL.md` tells Claude to look for the first kind.

## How it fits with the other repos

- [paramorph-studio](https://github.com/YuvrajGupta1808/paramorph-studio): will link this repo and copy the skills to every other repo. Neither is done yet.
- Every other repo: will get its copy from there. A skill is changed here, never in a copy.

The skills help to write Paramorph. They are not part of the app.

The full list of repos is in [paramorph-studio](https://github.com/YuvrajGupta1808/paramorph-studio/tree/develop#repositories).

## License

[MIT](LICENSE)
