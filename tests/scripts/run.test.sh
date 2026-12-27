#!/usr/bin/env bash
# Tests the run of all test files, on a copy of it with test files of its own.
set -euo pipefail

# shellcheck source=../library.sh
source "$(dirname "${BASH_SOURCE[0]}")/../library.sh"

# Takes the last command of each test file, and prints the outcome and the last line of a run over them.
print_run() {
    local command directory
    local file_count=0
    directory="$(mktemp -d "${WORK_DIRECTORY}/run.XXXXXX")"
    mkdir "${directory}/sample"
    cp "${REPOSITORY_DIRECTORY}/tests/run.sh" "${directory}"
    for command in "$@"; do
        file_count=$((file_count + 1))
        echo "${command}" > "${directory}/sample/${file_count}.test.sh"
    done
    echo "$(print_outcome bash "${directory}/run.sh"): $(tail -n 1 "${WORK_DIRECTORY}/output")"
}

test_run() {
    assert_equals "the counts of all files are added" "passes: 5 passed, 0 failed" "$(print_run 'echo "2 passed, 0 failed"' 'echo "3 passed, 0 failed"')"
    assert_equals "a file with a failure fails the run" "refused 1: 2 passed, 1 failed" "$(print_run 'echo "2 passed, 1 failed"; exit 1')"
    assert_equals "a file that stops before its end fails the run" "refused 1: 1 passed, 0 failed" "$(print_run 'echo "1 passed, 0 failed"' 'exit 0')"
}

run_tests
