# The skill pre-commit

- Issue: [paramorph-studio #52](https://github.com/YuvrajGupta1808/paramorph-studio/issues/52)
- Status: Done
- Started: 2026-12-27

This is pull request 3 of the plan `paramorph-studio/.plans/0052-claude-skills/`, which covers all three skills.

## Goal

The mistakes that the reviewer finds most often are found before a pull request, by the Claude that wrote the change. No key and no commit that this skill has not read reaches GitHub from a Claude session.

## Out of scope

- The sync into the other repos, with the settings that switch the hooks on. That is pull request 4, in paramorph-studio.
- The skills `review-plan` and `write-plan`.

## Approach

- `SKILL.md` lets Claude read the whole branch against nine points, in the order in which they have blocked pull requests. It fixes what it finds, runs the tests and marks the newest commit as checked.
- `check-dev-bible.sh`, with an awk program, finds what needs no judgement: debug code, `TODO` without a plan, empty `catch` blocks, banned type names, skipped tests, keys and `.env` files. It uses only bash, git, awk and the standard tools `cat`, `dirname`, `sed`, `sort` and `tr`.
- The hook `pre-commit` runs the script on each commit, except a merge, a cherry-pick and a revert. The hook `pre-push` looks for keys in every commit that a push makes public, and refuses commits without a mark.
- `switch-on.sh` copies the hooks from `origin/develop` into the git directory when a session starts. It reuses Claude Code's `SessionStart` hook and git's own `core.hooksPath`.

## Steps

- [x] The script, with a test for each rule, each edge and each way out
- [x] The two hooks, tested with real git in temporary repos
- [x] The script that switches the hooks on, tried in real sessions of Claude Code 2.1.358
- [x] `SKILL.md`
- [x] The trial of `SKILL.md`: a branch with one planted mistake for each of its nine points, read by an agent that has only the skill. It found all nine
- [x] The skill run on this branch, and what it found fixed

## Done when

- `npm run lint`, `npm test` and `npm run build` pass on macOS and in CI on Linux.
- The script reports nothing on the 110 own commits of the nine repos so far, except the fake keys in two old tests.
- The trial finds every planted mistake.
- On a real branch, the skill finds what the reviewer found there. Tried on paramorph-studio #56 at 4fe94b9: it found the warning and one of the two suggestions. The other one, a consequence that the text left out, is now part of point 1.

## Decisions

- The script refuses with exit code 3. bash and git use 1 for faults of their own, so with 1 a broken check would look like a refusal.
- The script reads three lines of context around each change. That finds a `catch` block that lost its body, and a way out on an unchanged line above.
- The script reads no replacement that `git replace` made. A push sends the original objects, so a key in one would go out unseen.
- The script reads a file also when `.gitattributes` hides its diff, because a key can stand in any file.
- A `catch` block with a comment in it is no finding of the script. Whether the reason is good is for the skill's point 8.
- A mark covers its commit and all commits below it, because the skill reads the whole branch. That holds also for a push that ends below the marked commit. At first such a push was refused.
- A mark is the ID of a commit. At first it was the ID of its tree, so that a new message needed no new check. But then a commit and its revert after the mark had the marked tree again, and both were pushed unread.
- The mark file keeps older marks, so that a change between two branches needs no second check.
- `pre-push` and `--branch` look for keys and `.env` files in every single commit and its message, also under a mark. A key that a later commit takes out is still public after a push. The other rules read only the whole diff, because a mistake in the code is gone once it is repaired.
- `pre-push` looks only at commits that `origin` does not have yet. Another remote can be a folder on the same computer, so what it has counts as unread. Otherwise a new branch without own commits would be refused for the newest commit of `develop`.
- `pre-push` looks at both sides of a merge. At first it followed only the branch itself, so a merge of a local branch, such as one that another agent wrote in a worktree, brought in commits that nobody had checked.
- `pre-push` asks for a mark on a merge that git did not make by itself. The edits that settle a conflict are lines that nobody else has checked. `git merge-tree` repeats the merge. Of a merge of three or more commits it repeats only the first two, so such a merge needs a mark.
- `pre-commit` leaves out a merge, a cherry-pick and a revert. Their lines are mostly those of other commits, which were checked there, so the hook would refuse a commit for a mistake that its author did not write. What is added while a conflict is settled goes unread at that moment. `pre-push` asks for a mark on such a commit and looks for keys in it.
- When the check breaks, `pre-push` refuses and `pre-commit` only warns. At first both let through, but after a push it is too late to stop a key. A repo without the skill on its `develop` and its `main` is refused nothing, also when a file of the hooks is missing.
- `pre-push` refuses a tag, and a push straight to `develop` or `main`, also one that deletes them. The Dev Bible leaves both to the owner and the release workflow, and the hooks are on only in Claude's sessions. At first a tag was checked like a branch.
- Git runs a copy of the hooks from `origin/develop`. The first design set `core.hooksPath` to the folder in the work tree. There a branch from a fork could bring its own `post-checkout`, and git ran it as soon as the branch was checked out.
- The copy lies in the repo's git directory and not under `~/.claude`, so each repo has the version of its own `develop`, and a clone that is deleted leaves nothing behind.
- A clone that knows only `main` gets the hooks from `origin/main`. At first a session in such a clone started without them.
- The script itself is read from `origin/develop` too, with `git show` in the command of `settings.json`. It uses the full name `refs/remotes/origin/develop`, because a pull request from a fork can create a local branch called `origin/develop`, and git prefers that one.
- The skill runs the script of `origin/develop` as well, and not the one in the work tree. A foreign branch can change that one, and a `hotfix/` branch may not have it yet. At first such a branch was told to merge `develop`, which brings unreleased work into a hotfix.
- Each hook runs the repo's own hook of its name also from a folder that the repo sets with `core.hooksPath`. At first it looked only in `.git/hooks`, and a repo with husky lost its checks.
- The hooks check only a repo with the skill on its own `develop` or `main`. A clone with a single branch knows only `main`, and with `develop` alone its pushes went out unchecked. The path is absolute, so git also runs them in the temporary repos of tests.
- Tried with `claude -p` in throwaway repos: our hooks ran for a commit through the Bash tool, from a subagent, in a worktree, in a submodule, after a resume and after a compaction. Hooks that a checked-out branch brought did not run. Its `.claude/settings.json` did take effect in the running session, which is a limit of Claude Code.
