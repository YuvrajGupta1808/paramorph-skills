#!/usr/bin/env bash
# Runs every test file, in any folder below this one, at the same time. Run from anywhere: bash tests/run.sh
set -euo pipefail

OUTPUT_DIRECTORY="$(mktemp -d)"
readonly OUTPUT_DIRECTORY
readonly SUMMARY_PATTERN='^[0-9]+ passed, [0-9]+ failed$'
TESTS_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly TESTS_DIRECTORY
trap 'rm -rf "${OUTPUT_DIRECTORY}"' EXIT

main() {
    local test_files=()
    local process_ids=()
    local index path
    local exit_code=0

    while IFS= read -r path; do
        test_files+=("${path}")
    done < <(find "${TESTS_DIRECTORY}" -type f -name '*.test.sh' | sort)
    if [ "${#test_files[@]}" -eq 0 ]; then
        echo "FAIL no test file found in ${TESTS_DIRECTORY}"
        return 1
    fi
    for index in "${!test_files[@]}"; do
        bash "${test_files[index]}" > "${OUTPUT_DIRECTORY}/${index}" 2>&1 &
        process_ids+=("$!")
    done
    for index in "${!test_files[@]}"; do
        wait "${process_ids[index]}" || exit_code=1
        echo "${test_files[index]#"${TESTS_DIRECTORY}/"}"
        sed 's/^/  /' "${OUTPUT_DIRECTORY}/${index}"
        if ! grep -Eq "${SUMMARY_PATTERN}" "${OUTPUT_DIRECTORY}/${index}"; then
            echo "  FAIL the file stopped before its end, so the total below leaves its tests out"
            exit_code=1
        fi
    done
    cat "${OUTPUT_DIRECTORY}"/* | awk -v pattern="${SUMMARY_PATTERN}" '$0 ~ pattern { passed += $1; failed += $3 } END { print passed " passed, " failed " failed" }'
    return "${exit_code}"
}

main "$@"
