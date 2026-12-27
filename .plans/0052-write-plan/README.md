# The skill write-plan

- Issue: [paramorph-studio #52](https://github.com/YuvrajGupta1808/paramorph-studio/issues/52)
- Status: Active
- Started: 2026-12-27

This is pull request 6 of the plan `paramorph-studio/.plans/0052-claude-skills/`. Its `skills.md` says what the skill does and how it is tested. This file holds only what is decided while building.

## Goal

An agent that is asked to plan a change writes a folder in `.plans/` that the owner can read on GitHub, asks at most one message of questions, and has the plan checked before any code.

## Out of scope

- The skill `review-plan`, which is built in a pull request of its own.
- The sync into the other repos. That is pull request 7, in paramorph-studio.
- New rules in the Dev Bible, and changes to `.plans/README.md` and `.plans/TEMPLATE.md`, which the sync copies here.

## Steps

- [x] `SKILL.md` and the two templates
- [x] The build check refuses a skill that links to a file it does not have, with a test
- [ ] Trial 1: a fresh agent plans a small feature for paramorph-studio, and the plan is read as a strict checker would
- [ ] Trial 2: the same with another request, after the corrections from trial 1
- [ ] The skill `pre-commit` run on this branch

## Done when

- `npm run lint`, `npm test` and `npm run build` pass.
- In a new session, "plan ..." without the skill's name loads the skill, and the result is a folder.
- The plan of trial 2 has no wrong statement about the code, no missing area and no step without a test, and the agent asked nothing that the code answers.

## Decisions

- 2026-12-27: one template for all area files instead of one for each area. They have the same five sections, and only "What changes" differs, which a table in `SKILL.md` says.
- 2026-12-27: each question carries a recommendation, so that one "yes" answers all of them. The owner wants few questions.
- 2026-12-27: without an answer the agent goes on with its recommendations and marks them as assumed. Otherwise a session without a person would end without a plan.
- 2026-12-27: the skill stops after the plan, unless the owner asked to build it too. The plan is there for the owner to decide on.
