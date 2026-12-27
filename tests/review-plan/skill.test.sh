#!/usr/bin/env bash
# Tests the settings that keep a plan check apart from the conversation and from the files.
set -euo pipefail

# shellcheck source=../library.sh
source "$(dirname "${BASH_SOURCE[0]}")/../library.sh"
# shellcheck source=../../scripts/print-field.sh
source "${REPOSITORY_DIRECTORY}/scripts/print-field.sh"

readonly SKILL_FILE="${REPOSITORY_DIRECTORY}/skills/review-plan/SKILL.md"

test_own_agent() {
    assert_equals "the check runs in an agent that has not seen the conversation" "fork" "$(print_field "${SKILL_FILE}" context)"
}

test_caller_waits() {
    assert_equals "the caller waits for the report" "false" "$(print_field "${SKILL_FILE}" background)"
}

test_blocked_tools() {
    assert_equals "the check can neither edit a file nor start an agent" "Agent, Edit, NotebookEdit, Write" "$(print_field "${SKILL_FILE}" disallowed-tools)"
}

test_effort() {
    assert_equals "the check runs at the effort the owner asked for" "max" "$(print_field "${SKILL_FILE}" effort)"
}

test_plan_from_the_caller() {
    # shellcheck disable=SC2016 # Claude Code puts the path in for this word, not the shell.
    assert_equals "the skill says once where the plan of the caller goes" "1" "$(grep -cF '$ARGUMENTS' "${SKILL_FILE}")"
}

run_tests
