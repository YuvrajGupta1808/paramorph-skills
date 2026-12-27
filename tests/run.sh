#!/usr/bin/env bash
# Runs every test file at the same time. Run from anywhere: bash tests/run.sh
set -euo pipefail

TESTS_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly TESTS_DIRECTORY
readonly SUMMARY_PATTERN='^[0-9]+ passed, [0-9]+ failed$'
OUTPUT_DIRECTORY="$(mktemp -d)"
readonly OUTPUT_DIRECTORY
trap 'rm -rf "${OUTPUT_DIRECTORY}"' EXIT

main() {
    local test_files=("${TESTS_DIRECTORY}"/*/*.test.sh)
    local process_ids=()
    local index
    local exit_code=0

    for index in "${!test_files[@]}"; do
        bash "${test_files[index]}" > "${OUTPUT_DIRECTORY}/${index}" 2>&1 &
        process_ids+=("$!")
    done
    for index in "${!test_files[@]}"; do
        wait "${process_ids[index]}" || exit_code=1
        echo "${test_files[index]#"${TESTS_DIRECTORY}/"}"
        sed 's/^/  /' "${OUTPUT_DIRECTORY}/${index}"
        # A file that stops halfway prints no summary.
        grep -Eq "${SUMMARY_PATTERN}" "${OUTPUT_DIRECTORY}/${index}" || exit_code=1
    done
    cat "${OUTPUT_DIRECTORY}"/* | awk '/^[0-9]+ passed, [0-9]+ failed$/ { passed += $1; failed += $3 } END { print passed " passed, " failed " failed" }'
    return "${exit_code}"
}

main "$@"
