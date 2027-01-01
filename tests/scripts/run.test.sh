#!/usr/bin/env bash
# Tests the run of all test files, on a copy of it with test files of its own.
set -euo pipefail

# shellcheck source=../library.sh
source "$(dirname "${BASH_SOURCE[0]}")/../library.sh"

# Prints a folder with run.sh and no test file.
create_tests_directory() {
    local directory
    directory="$(mktemp -d "${WORK_DIRECTORY}/run.XXXXXX")"
    mkdir -p "${directory}/sample/folder"
    cp "${REPOSITORY_DIRECTORY}/tests/run.sh" "${directory}"
    echo "${directory}"
}

# Prints the outcome and the last line of a run over the test files of this folder.
print_run_in() {
    echo "$(print_outcome bash "$1/run.sh"): $(tail -n 1 "${WORK_DIRECTORY}/output")"
}

# Takes the last command of each test file, and prints how a run over them ends.
print_run() {
    local command directory
    local file_count=0
    directory="$(create_tests_directory)"
    for command in "$@"; do
        file_count=$((file_count + 1))
        echo "${command}" > "${directory}/sample/${file_count}.test.sh"
    done
    print_run_in "${directory}"
}

test_file_in_a_deeper_folder() {
    local directory
    directory="$(create_tests_directory)"
    echo 'echo "1 passed, 0 failed"' > "${directory}/sample/a.test.sh"
    echo 'echo "2 passed, 0 failed"' > "${directory}/sample/folder/b.test.sh"

    assert_equals "a test file in a deeper folder runs too" "passes: 3 passed, 0 failed" "$(print_run_in "${directory}")"
}

test_run_without_test_files() {
    assert_equals "a run that finds no test file fails" "refused 1" "$(print_run | cut -d : -f 1)"
}

test_search_that_fails() {
    local directory
    directory="$(create_tests_directory)"
    echo 'echo "1 passed, 0 failed"' > "${directory}/sample/a.test.sh"
    mkdir "${directory}/tools"
    create_broken_find "${directory}/tools/find" "${directory}/sample/a.test.sh"

    assert_equals "a search that fails fails the run, also when it found a test file" "refused 1" \
        "$(PATH="${directory}/tools:${PATH}" print_outcome bash "${directory}/run.sh")"
}

test_run() {
    assert_equals "the counts of all files are added" "passes: 5 passed, 0 failed" "$(print_run 'echo "2 passed, 0 failed"' 'echo "3 passed, 0 failed"')"
    assert_equals "a file with a failure fails the run" "refused 1: 2 passed, 1 failed" "$(print_run 'echo "2 passed, 1 failed"; exit 1')"
    assert_equals "a file that stops before its end fails the run" "refused 1: 1 passed, 0 failed" "$(print_run 'echo "1 passed, 0 failed"' 'exit 0')"
}

run_tests
