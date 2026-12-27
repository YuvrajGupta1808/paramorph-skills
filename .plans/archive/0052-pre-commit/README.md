# The skill pre-commit

- Issue: [paramorph-studio #52](https://github.com/YuvrajGupta1808/paramorph-studio/issues/52)
- Status: Done
- Started: 2026-12-27

This is pull request 3 of the plan `paramorph-studio/.plans/0052-claude-skills/`. That plan holds the goal, the approach and the decisions: `skills.md` for the skill and its script, `infra.md` for the hooks. This file holds only what is decided while building.

## Out of scope

- The sync into the other repos and the setting that switches the hooks on. That is pull request 4, in paramorph-studio.
- The skills `review-plan` and `write-plan`.

## Steps

- [x] The script, with a test for each rule, each edge and each way out
- [x] The two hooks, tested with real git in temporary repos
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
- `pre-push` lets tags through. Only a branch gets a pull request, and release tags belong to the owner.
