#!/usr/bin/env bash
# Tests the check that each skill can be copied and loaded.
set -euo pipefail

# shellcheck source=../library.sh
source "$(dirname "${BASH_SOURCE[0]}")/../library.sh"

# Prints a folder with one good skill, "sample", that has a hook.
create_skills_directory() {
    local directory
    directory="$(mktemp -d "${WORK_DIRECTORY}/skills.XXXXXX")"
    mkdir -p "${directory}/sample/hooks"
    printf -- '---\nname: sample\ndescription: A sample.\n---\n\n# Sample\n' > "${directory}/sample/SKILL.md"
    printf '#!/bin/sh\n' > "${directory}/sample/hooks/pre-commit"
    chmod +x "${directory}/sample/hooks/pre-commit"
    echo "${directory}"
}

print_check_outcome() {
    print_outcome bash "${REPOSITORY_DIRECTORY}/scripts/check-skills.sh" "$1"
}

# Prints the outcome for a skill whose SKILL.md has these lines between the "---" lines.
print_outcome_with_fields() {
    local directory
    directory="$(create_skills_directory)"
    printf -- '---\n%b\n---\n' "$1" > "${directory}/sample/SKILL.md"
    print_check_outcome "${directory}"
}

test_check_skills() {
    local directory
    assert_equals "a complete skill passes" "passes" "$(print_check_outcome "$(create_skills_directory)")"
    assert_equals "another name than the folder's is refused" "refused 1" "$(print_outcome_with_fields 'name: other\ndescription: A sample.')"
    assert_equals "a missing description is refused" "refused 1" "$(print_outcome_with_fields 'name: sample')"
    directory="$(create_skills_directory)"
    printf '\n---\nname: sample\ndescription: A sample.\n---\n' > "${directory}/sample/SKILL.md"
    assert_equals "fields that do not start in the first line are refused" "refused 1" "$(print_check_outcome "${directory}")"
    directory="$(create_skills_directory)"
    printf -- '---\nname: sample\ndescription: A sample.\n' > "${directory}/sample/SKILL.md"
    assert_equals "fields without the closing line are refused" "refused 1" "$(print_check_outcome "${directory}")"
    assert_equals "a description of 1024 characters passes" "passes" "$(print_outcome_with_fields "name: sample\ndescription: $(printf '%01024d' 0)")"
    assert_equals "a longer description is refused" "refused 1" "$(print_outcome_with_fields "name: sample\ndescription: $(printf '%01025d' 0)")"
    assert_equals "a description below its field is refused" "refused 1" "$(print_outcome_with_fields 'name: sample\ndescription: >\n  A sample.')"
    assert_equals "a description below its field with kept line ends is refused" "refused 1" "$(print_outcome_with_fields 'name: sample\ndescription: |-\n  A sample.')"
    assert_equals "a description that has no text below its field is refused" "refused 1" "$(print_outcome_with_fields 'description: >\nname: sample')"
    assert_equals "a description that goes on below its line is refused" "refused 1" "$(print_outcome_with_fields 'name: sample\ndescription: A\n\n  sample.')"
    assert_equals "a field with lines below it after the description passes" "passes" \
        "$(print_outcome_with_fields 'name: sample\ndescription: A sample.\nmetadata:\n  kind: sample')"
    assert_equals "a skill that grants itself tools is refused" "refused 1" "$(print_outcome_with_fields 'name: sample\ndescription: A sample.\nallowed-tools: Bash')"
    assert_equals "a skill that grants itself a list of tools is refused" "refused 1" \
        "$(print_outcome_with_fields 'name: sample\ndescription: A sample.\nallowed-tools:\n  - Bash')"
    assert_equals "a description may name the field" "passes" "$(print_outcome_with_fields 'name: sample\ndescription: "Explains allowed-tools: Bash"')"
    assert_equals "a colon in a description without quotes is refused" "refused 1" "$(print_outcome_with_fields 'name: sample\ndescription: Explains: a sample.')"
    assert_equals "a colon at the end of a description without quotes is refused" "refused 1" "$(print_outcome_with_fields 'name: sample\ndescription: Explains:')"
    assert_equals "a comment in a description without quotes is refused" "refused 1" "$(print_outcome_with_fields 'name: sample\ndescription: Explains #1.')"
    assert_equals "a colon inside a word of a description passes" "passes" "$(print_outcome_with_fields 'name: sample\ndescription: Explains a:b.')"

    directory="$(create_skills_directory)"
    chmod -x "${directory}/sample/hooks/pre-commit"
    assert_equals "a hook that git cannot run is refused" "refused 1" "$(print_check_outcome "${directory}")"
    directory="$(create_skills_directory)"
    mkdir "${directory}/empty"
    assert_equals "a folder without a SKILL.md is refused" "refused 1" "$(print_check_outcome "${directory}")"
    assert_equals "a folder without skills is refused" "refused 1" "$(print_check_outcome "${directory}/empty")"
}

run_tests
