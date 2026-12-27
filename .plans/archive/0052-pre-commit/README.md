# The skill pre-commit

- Issue: [paramorph-studio #52](https://github.com/YuvrajGupta1808/paramorph-studio/issues/52)
- Status: Done
- Started: 2026-12-27

This is pull request 3 of the plan `paramorph-studio/.plans/0052-claude-skills/`. That plan holds the goal, the approach and the decisions: `skills.md` for the skill and its script, `infra.md` for the hooks. This file holds only what is decided while building.

## Out of scope

- The sync into the other repos, with the settings that switch the hooks on. That is pull request 4, in paramorph-studio.
- The skills `review-plan` and `write-plan`.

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
- The script reads a file also when `.gitattributes` hides its diff, because a key can stand in any file.
- A `catch` block with a comment in it is no finding of the script. Whether the reason is good is for the skill's point 8.
- A mark covers its commit and all commits below it, because the skill reads the whole branch.
- The mark file keeps older marks, so that a change between two branches needs no second check.
- `pre-push` looks only at commits that no remote has yet. Otherwise a new branch without own commits would be refused for the newest commit of `develop`.
- `pre-push` looks at both sides of a merge. At first it followed only the branch itself, so a merge of a local branch, such as one that another agent wrote in a worktree, brought in commits that nobody had checked.
- `pre-push` asks for a mark on a merge that git did not make by itself. The edits that settle a conflict are lines that nobody else has checked. A merge of three or more commits counts as such a merge, because `git show --remerge-diff` does not repeat it.
- When the check breaks, `pre-push` refuses and `pre-commit` only warns. At first both let through, but after a push it is too late to stop a key. A repo without the skill on its `develop` is refused nothing, also when a file of the hooks is missing.
- `pre-push` lets tags through. Only a branch gets a pull request, and release tags belong to the owner.
- Git runs a copy of the hooks from `origin/develop`. The first design set `core.hooksPath` to the folder in the work tree. There a branch from a fork could bring its own `post-checkout`, and git ran it as soon as the branch was checked out.
- The copy lies in the repo's git directory and not under `~/.claude`, so each repo has the version of its own `develop`, and a clone that is deleted leaves nothing behind.
- The script itself is read from `origin/develop` too, with `git show` in the command of `settings.json`. It uses the full name `refs/remotes/origin/develop`, because a pull request from a fork can create a local branch called `origin/develop`, and git prefers that one.
- The hooks check only a repo with the skill on its own `develop`. The path is absolute, so git also runs them in the temporary repos of tests.
- Tried with `claude -p` in throwaway repos: our hooks ran for a commit through the Bash tool, from a subagent, in a worktree, in a submodule, after a resume and after a compaction. Hooks that a checked-out branch brought did not run. Its `.claude/settings.json` did take effect in the running session, which is a limit of Claude Code.
