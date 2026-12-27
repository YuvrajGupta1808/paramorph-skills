#!/usr/bin/env bash
# Tests the check that each skill can be copied and loaded.
set -euo pipefail

# shellcheck source=../library.sh
source "$(dirname "${BASH_SOURCE[0]}")/../library.sh"

# Prints a folder with one good skill, "sample", that has a hook.
new_skills_directory() {
    local directory
    directory="$(mktemp -d "${WORK_DIRECTORY}/skills.XXXXXX")"
    mkdir -p "${directory}/sample/hooks"
    printf -- '---\nname: sample\ndescription: A sample.\n---\n\n# Sample\n' > "${directory}/sample/SKILL.md"
    printf '#!/bin/sh\n' > "${directory}/sample/hooks/pre-commit"
    chmod +x "${directory}/sample/hooks/pre-commit"
    echo "${directory}"
}

check_outcome() {
    print_outcome bash "${REPOSITORY_DIRECTORY}/scripts/check-skills.sh" "$1"
}

# Prints the outcome for a skill whose SKILL.md has these lines between the "---" lines.
outcome_with_fields() {
    local directory
    directory="$(new_skills_directory)"
    printf -- '---\n%b\n---\n' "$1" > "${directory}/sample/SKILL.md"
    check_outcome "${directory}"
}

test_check_skills() {
    local directory
    assert_equals "a complete skill passes" "passes" "$(check_outcome "$(new_skills_directory)")"
    assert_equals "another name than the folder's is refused" "refused 1" "$(outcome_with_fields 'name: other\ndescription: A sample.')"
    assert_equals "a missing description is refused" "refused 1" "$(outcome_with_fields 'name: sample')"
    assert_equals "a description of 1024 characters passes" "passes" "$(outcome_with_fields "name: sample\ndescription: $(printf '%01024d' 0)")"
    assert_equals "a longer description is refused" "refused 1" "$(outcome_with_fields "name: sample\ndescription: $(printf '%01025d' 0)")"
    assert_equals "a skill that grants itself tools is refused" "refused 1" "$(outcome_with_fields 'name: sample\ndescription: A sample.\nallowed-tools: Bash')"

    directory="$(new_skills_directory)"
    chmod -x "${directory}/sample/hooks/pre-commit"
    assert_equals "a hook that git cannot run is refused" "refused 1" "$(check_outcome "${directory}")"
    directory="$(new_skills_directory)"
    mkdir "${directory}/empty"
    assert_equals "a folder without a SKILL.md is refused" "refused 1" "$(check_outcome "${directory}")"
    assert_equals "a folder without skills is refused" "refused 1" "$(check_outcome "${directory}/empty")"
}

# Prints the outcome for a skill whose SKILL.md ends with this text and that has the file template.md.
outcome_with_text() {
    local directory
    directory="$(new_skills_directory)"
    echo "$1" >> "${directory}/sample/SKILL.md"
    touch "${directory}/sample/template.md"
    check_outcome "${directory}"
}

test_links_of_a_skill() {
    assert_equals "a link to a file of the skill passes" "passes" "$(outcome_with_text 'Copy [the template](template.md) and [its end](template.md#end).')"
    assert_equals "a link to a missing file is refused" "refused 1" "$(outcome_with_text 'Copy [one](template.md) and [another](other.md).')"
    assert_equals "a link to a website or to a heading passes" "passes" "$(outcome_with_text 'See [this](https://example.invalid/a.md) and [that](#sample).')"
}

run_tests
