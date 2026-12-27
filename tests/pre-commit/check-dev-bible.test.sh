#!/usr/bin/env bash
# Tests the commands of the script that the skill runs by hand.
set -euo pipefail

# shellcheck source=../library.sh
source "$(dirname "${BASH_SOURCE[0]}")/../library.sh"

readonly EXIT_REFUSED=3
readonly UNKNOWN_COMMIT="1111111111111111111111111111111111111111"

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

test_branch_behind_its_base() {
    local repository
    repository="$(new_repository)"
    commit_unchecked "${repository}" old.ts "debugger;"
    git -C "${repository}" switch --quiet --create feature/x
    commit_unchecked "${repository}" a.ts
    git -C "${repository}" switch --quiet develop
    git -C "${repository}" rm --quiet old.ts
    git -C "${repository}" commit --quiet --message "remove old.ts"
    git -C "${repository}" switch --quiet feature/x

    assert_equals "what develop changed since then is not the branch's change" "" "$(run_check "${repository}" --branch develop)"
}

test_branch_without_base() {
    assert_equals "a base that does not exist breaks the check and does not pass" "refused 128" \
        "$(print_outcome run_check "$(new_repository)" --branch origin/develop)"
}

test_renamed_file() {
    local repository
    repository="$(new_repository)"
    commit_unchecked "${repository}" old.ts "debugger;"
    git -C "${repository}" mv old.ts new.ts

    assert_equals "the old lines of a renamed file are not added lines" "" "$(run_check "${repository}" --staged)"
}

test_attribute_that_hides_a_diff() {
    local repository
    repository="$(new_repository)"
    echo "*.ts -diff" > "${repository}/.gitattributes"
    echo "debugger;" > "${repository}/a.ts"
    git -C "${repository}" add --all

    assert_equals "a file is read also when .gitattributes hides its diff" "a.ts:1" "$(run_check "${repository}" --staged | cut -d : -f 1-2)"
}

test_file_that_is_only_announced() {
    local repository
    repository="$(new_repository)"
    touch "${repository}/.env"
    git -C "${repository}" add --intent-to-add .env

    assert_equals "a file from add --intent-to-add is not part of the commit" "" "$(run_check "${repository}" --staged)"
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

test_start_from_folder() {
    local repository
    repository="$(new_repository)"
    mkdir -p "${repository}/.plans" "${repository}/src"
    touch "${repository}/.plans/upload-limit.md"
    echo "// TODO(upload-limit): later" > "${repository}/src/a.ts"
    git -C "${repository}" add --all

    assert_equals "the check finds the plans from a folder of the repo" "passes" \
        "$(cd "${repository}/src" && print_outcome bash "../${INSTALLED_SKILL}/check-dev-bible.sh" --staged)"
}

test_env_file_beside_a_fault() {
    local repository
    repository="$(new_repository)"
    touch "${repository}/.env"
    git -C "${repository}" add .env
    rm "${repository:?}/${INSTALLED_SKILL:?}/check-added-lines.awk"

    assert_equals "an .env file is refused also when the other check breaks" "refused ${EXIT_REFUSED}" "$(print_outcome run_check "${repository}" --staged)"
}

# Gives the script git's pre-push lines for these commits, and prints the outcome.
pushed_outcome() {
    local repository="$1"
    shift
    printf 'refs/heads/x %s refs/heads/x 0\n' "$@" > "${WORK_DIRECTORY}/refs"
    print_outcome run_check "${repository}" --pushed < "${WORK_DIRECTORY}/refs"
}

test_pushed_commit_that_git_does_not_know() {
    local repository
    repository="$(new_repository)"

    assert_equals "a commit that git does not know breaks the check and does not pass" "refused 128" "$(pushed_outcome "${repository}" "${UNKNOWN_COMMIT}")"
    assert_equals "a refusal counts more than a later fault" "refused ${EXIT_REFUSED}" "$(pushed_outcome "${repository}" "$(git -C "${repository}" rev-parse HEAD)" "${UNKNOWN_COMMIT}")"
}

test_unknown_command() {
    assert_equals "an unknown command is no refusal" "refused 2" "$(print_outcome run_check "$(new_repository)" --unknown)"
}

run_tests
