# paramorph-skills

Claude Code skills for every Paramorph repo. A skill is a folder with instructions that Claude Code, an AI coding tool, loads for one kind of task. This repo is part of [Paramorph Studio](https://github.com/YuvrajGupta1808/paramorph-studio), an open-source CAD app (a program for designing parts) for single 3D parts, and a personal project by Yuvraj Gupta.

## Why it is a separate repo

Every Paramorph repo needs the same skills. They are written once here, and paramorph-studio will copy them to the other repos.

## Status

### Works today

No skill yet. Apart from this README, the repo holds only shared setup files, such as the CI workflows (automatic checks on GitHub), the coding rules in `CLAUDE.md` and the template for plans.

### Planned

| Skill | What it will do |
| --- | --- |
| `pre-commit` | Check a change against the coding rules before it is pushed |
| `review-plan` | Check a plan before any code is written |
| `write-plan` | Write a plan as a folder, with one file for each area that changes |

The details are in the [issue for the skills](https://github.com/YuvrajGupta1808/paramorph-studio/issues/52).

## Run and test

There is nothing to run or test yet. The first code brings its build and test commands in the same pull request. Until then, CI checks only [the pull request itself](https://github.com/YuvrajGupta1808/paramorph-studio/blob/develop/standards/README.md#the-pipeline).

## How it fits with the other repos

- [paramorph-studio](https://github.com/YuvrajGupta1808/paramorph-studio): will link this repo and copy the skills to every other repo. Neither is done yet.
- Every other repo: will get its copy from there. A skill is changed here, never in a copy.

The skills help to write Paramorph. They are not part of the app.

The full list of repos is in [paramorph-studio](https://github.com/YuvrajGupta1808/paramorph-studio/tree/develop#repositories).

## License

[MIT](LICENSE)
