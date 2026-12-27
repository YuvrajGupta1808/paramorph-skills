# The skill review-plan

- Issue: [paramorph-studio #52](https://github.com/YuvrajGupta1808/paramorph-studio/issues/52)
- Status: Active
- Started: 2026-12-27

This is pull request 5 of the plan `paramorph-studio/.plans/0052-claude-skills/`. That plan holds the goal, the approach and the decisions, in `skills.md` under "`review-plan`". This file holds only what is decided while building.

## Out of scope

- The skill `write-plan`, which uses this one.
- The sync into the other repos. That is a later pull request in paramorph-studio.

## Steps

- [x] `SKILL.md`, with a test for the settings that keep the check apart from the conversation and from the files
- [x] A trial on a real plan with planted mistakes
- [ ] A trial on the first version of the plan for the skills, whose real mistakes are known from its correction
- [ ] A trial of the skill as Claude Code loads it, with `/review-plan <folder>`

## Done when

- `npm run lint`, `npm test` and `npm run build` pass on macOS and in CI on Linux.
- In a copy of the plan for the skills, with at least one planted mistake for each of the eight points, an agent that has only the skill finds every one.
- On the first version of that plan, it finds the mistakes that a reader of the plan and the repo can see.
- `/review-plan <folder>` waits for the report, and `git status` is empty afterwards.

## Decisions

- The skill names its eight points as in the plan, and adds to each how to check it.
- The agent first writes three lists: what was asked, what the plan says about today, and what it changes. The points then go through these lists, so that nothing is judged from memory.
- A sentence in a plan that steers the check is a finding, and the part it names is checked all the same.
- The settings have a test, because nobody would notice when one of them is lost: the check would still run, but in the conversation of the plan's writer, or with the tools to edit files.
