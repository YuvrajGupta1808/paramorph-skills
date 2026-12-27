#!/usr/bin/env bash
# Tests the commands of the script that the skill runs by hand.
set -euo pipefail

# shellcheck source=../library.sh
source "$(dirname "${BASH_SOURCE[0]}")/../library.sh"

readonly EXIT_REFUSED=3

test_branch() {
    local repository
    repository="$(new_repository)"
    commit_unchecked "${repository}" old.ts "debugger;"
    git -C "${repository}" switch --quiet --create feature/x
    commit_unchecked "${repository}" a.ts "debugger;"
    commit_unchecked "${repository}" b.ts

    assert_equals "the branch check finds what an older commit of the branch added" "a.ts:1" \
        "$(run_check "${repository}" --branch develop | cut -d : -f 1-2)"
    assert_equals "the branch check refuses" "refused ${EXIT_REFUSED}" "$(print_outcome run_check "${repository}" --branch develop)"
}

test_branch_without_base() {
    assert_equals "a base that does not exist breaks the check and does not pass" "refused 128" \
        "$(print_outcome run_check "$(new_repository)" --branch origin/develop)"
}

test_mark_with_open_changes() {
    local repository
    repository="$(new_repository)"
    commit_unchecked "${repository}" a.ts
    echo "stop();" > "${repository}/a.ts"

    assert_equals "a change that is not committed cannot be marked" "refused ${EXIT_REFUSED}" "$(print_outcome run_check "${repository}" --mark-checked)"
}

test_mark_with_untracked_file() {
    local repository
    repository="$(new_repository)"
    touch "${repository}/notes.txt"

    assert_equals "a file outside git does not stop the mark" "passes" "$(print_outcome run_check "${repository}" --mark-checked)"
}

test_mark_is_not_committed() {
    local repository
    repository="$(new_repository)"
    run_check "${repository}" --mark-checked > /dev/null

    assert_equals "the mark is no file of the repo" "" "$(git -C "${repository}" status --porcelain)"
}

test_first_commit() {
    local repository
    repository="$(mktemp -d "${WORK_DIRECTORY}/empty.XXXXXX")"
    git -C "${repository}" init --quiet
    echo "debugger;" > "${repository}/a.ts"
    git -C "${repository}" add --all

    assert_equals "the first commit of a repo is checked" "a.ts:1" \
        "$(cd "${repository}" && bash "${REPOSITORY_DIRECTORY}/skills/pre-commit/check-dev-bible.sh" --staged | cut -d : -f 1-2)"
}

test_unknown_command() {
    assert_equals "an unknown command is no refusal" "refused 2" "$(print_outcome run_check "$(new_repository)" --unknown)"
}

run_tests
