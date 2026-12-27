#!/usr/bin/env bash
# Tests the settings that keep a plan check apart from the conversation and from the files.
set -euo pipefail

# shellcheck source=../library.sh
source "$(dirname "${BASH_SOURCE[0]}")/../library.sh"

readonly SKILL_FILE="${REPOSITORY_DIRECTORY}/skills/review-plan/SKILL.md"

# Prints a setting from between the two "---" lines at the top of the skill.
print_setting() {
    awk -v prefix="$1: " '
        $0 == "---" { if (++marker_count == 2) exit; next }
        index($0, prefix) == 1 { print substr($0, length(prefix) + 1) }
    ' "${SKILL_FILE}"
}

test_own_agent() {
    assert_equals "the check runs in an agent that has not seen the conversation" "fork" "$(print_setting context)"
}

test_caller_waits() {
    assert_equals "the caller waits for the report" "false" "$(print_setting background)"
}

test_blocked_tools() {
    assert_equals "the check can neither edit a file nor start an agent" "Agent, Edit, NotebookEdit, Write" "$(print_setting disallowed-tools)"
}

test_effort() {
    assert_equals "the check runs at the effort the owner asked for" "max" "$(print_setting effort)"
}

test_plan_from_the_caller() {
    # shellcheck disable=SC2016 # Claude Code puts the path in for this word, not the shell.
    assert_equals "the skill says once where the plan of the caller goes" "1" "$(grep -cF '$ARGUMENTS' "${SKILL_FILE}")"
}

run_tests
