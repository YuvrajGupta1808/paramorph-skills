# The skill review-plan

- Issue: [paramorph-studio #52](https://github.com/YuvrajGupta1808/paramorph-studio/issues/52)
- Status: Done
- Started: 2026-12-27

This is pull request 5 of the plan `paramorph-studio/.plans/0052-claude-skills/`. That plan holds the goal, the approach and the decisions, in `skills.md` under "`review-plan`". This file holds only what is decided while building.

## Out of scope

- The skill `write-plan`, which uses this one.
- The sync into the other repos. That is a later pull request in paramorph-studio.

## Steps

- [x] `SKILL.md`, with a test for the settings that keep the check apart from the conversation and from the files
- [x] A trial on a real plan with ten planted mistakes. It found all ten
- [x] A trial on the first version of the plan for the skills. Its correction shows 20 mistakes that a reader of the plan and the repo could see, and the trial found 16 of them
- [x] A trial of the skill as Claude Code 2.1.358 loads it, with `/review-plan <folder>`. The session waited for the report and the repo was unchanged
- [x] The skill `pre-commit` run on this branch, and what it found fixed

## Done when

- `npm run lint`, `npm test` and `npm run build` pass on macOS and in CI on Linux.
- In a copy of the plan for the skills, with at least one planted mistake for each of the eight points, an agent that has only the skill finds every one.
- On the first version of that plan, it finds the mistakes that a reader of the plan and the repo can see. The four that it missed are named in the skill now, in general words: a "needs no change" that holds for one path only, a pull request that does several things, a pattern that knows one way of writing, and a script that has to run on two systems.
- `/review-plan <folder>` waits for the report, and `git status` is empty afterwards.

## Decisions

- The skill names its eight points as in the plan, and adds to each how to check it.
- The agent first writes three lists: what was asked, what the plan says about today, and what it changes. The points then go through these lists, so that nothing is judged from memory.
- A sentence in a plan that steers the check is a finding, and the part it names is checked all the same.
- The check starts no other agent, runs no full suite and no dry run. In the trial with `/review-plan` it ran four dry runs of the reviewer, which are sessions of Claude, and it took 40 minutes. Two agents that it had started reported after its end, and Claude's answer to them stood in the place of the report. `Agent` is therefore among the tools it cannot use.
- `disallowed-tools` leaves the shell, which could still change files. The check needs it to search and to try things, so for the shell only the text of the skill forbids changes.
- The settings have a test, because nobody would notice when one of them is lost: the check would still run, but in the conversation of the plan's writer, or with the tools to edit files.
