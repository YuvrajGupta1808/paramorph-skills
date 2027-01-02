#!/usr/bin/env bash
# Tests the check of the shell scripts, on a copy of it in a repo with one script.
set -euo pipefail

# shellcheck source=../library.sh
source "$(dirname "${BASH_SOURCE[0]}")/../library.sh"

# Prints a folder with lint.sh and one other script that holds this line.
create_scripts() {
    local directory
    directory="$(mktemp -d "${WORK_DIRECTORY}/lint.XXXXXX")"
    mkdir "${directory}/scripts" "${directory}/skills" "${directory}/tests" "${directory}/tools"
    cp "${REPOSITORY_DIRECTORY}/scripts/lint.sh" "${directory}/scripts"
    echo "$1" > "${directory}/tests/sample.sh"
    echo "${directory}"
}

# Runs lint.sh with only the programs that it needs, so without the ShellCheck of this computer.
print_lint_outcome() {
    local directory="$1"
    local is_ci="$2"
    local program
    for program in bash dirname find sort; do
        # A test can have put its own program there.
        if [ ! -e "${directory}/tools/${program}" ]; then
            ln -s "$(command -v "${program}")" "${directory}/tools/${program}"
        fi
    done
    print_outcome env CI="${is_ci}" PATH="${directory}/tools" bash "${directory}/scripts/lint.sh"
}

test_missing_shellcheck() {
    assert_equals "CI fails without ShellCheck" "refused 1" "$(print_lint_outcome "$(create_scripts ":")" true)"
    assert_equals "a computer without ShellCheck checks the syntax" "passes" "$(print_lint_outcome "$(create_scripts ":")" "")"
    assert_equals "a syntax error is refused also without ShellCheck" "refused 2" "$(print_lint_outcome "$(create_scripts "if")" "")"
}

test_git_hook() {
    local directory
    directory="$(create_scripts ":")"
    mkdir -p "${directory}/skills/sample/hooks"
    echo "if" > "${directory}/skills/sample/hooks/pre-commit"

    assert_equals "a syntax error in a git hook without a file ending is refused" "refused 2" "$(print_lint_outcome "${directory}" "")"
}

test_shellcheck_with_a_finding() {
    local directory
    directory="$(create_scripts ":")"
    printf '#!/bin/sh\nexit 1\n' > "${directory}/tools/shellcheck"
    chmod +x "${directory}/tools/shellcheck"

    assert_equals "a finding of ShellCheck is refused" "refused 1" "$(print_lint_outcome "${directory}" "")"
}

test_search_that_fails() {
    local directory
    directory="$(create_scripts ":")"
    create_broken_find "${directory}/tools/find" tests/sample.sh

    assert_equals "a search that fails is refused, also when it found a script" "refused 1" "$(print_lint_outcome "${directory}" "")"
}

run_tests
