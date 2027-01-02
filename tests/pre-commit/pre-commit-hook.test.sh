#!/usr/bin/env bash
# Tests the pre-commit hook with real git in temporary repos.
set -euo pipefail

# shellcheck source=../library.sh
source "$(dirname "${BASH_SOURCE[0]}")/../library.sh"

readonly BAD_LINE="debugger;"

# Commits with the hooks and prints the outcome.
print_commit_outcome() {
    print_outcome run_git_with_hooks -C "$1" commit "${@:2}"
}

# Adds a file with a mistake and stages it.
stage_mistake() {
    echo "${BAD_LINE}" > "$1/${2:-a.ts}"
    git -C "$1" add --all
}

test_ways_to_commit() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    commit_unchecked "${repository}" b.ts

    stage_mistake "${repository}"
    assert_equals "a staged change is checked" "refused 1" "$(print_commit_outcome "${repository}" --message x)"
    git -C "${repository}" restore --staged a.ts
    assert_equals "commit -a is checked" "refused 1" "$(print_commit_outcome "${repository}" --all --message x)"
    assert_equals "a commit of one path is checked" "refused 1" "$(print_commit_outcome "${repository}" --message x a.ts)"
    echo "stop();" >> "${repository}/b.ts"
    assert_equals "a commit of one path ignores the others" "passes" "$(print_commit_outcome "${repository}" --message x b.ts)"
    git -C "${repository}" add --all
    assert_equals "an amend is checked" "refused 1" "$(print_commit_outcome "${repository}" --amend --no-edit)"
}

test_commit_from_folder() {
    local repository
    repository="$(create_branch)"
    mkdir "${repository}/folder"
    stage_mistake "${repository}" folder/a.ts

    assert_equals "a commit from a folder of the repo is checked" "refused 1" "$(print_commit_outcome "${repository}/folder" --message x)"
}

test_commit_message() {
    local repository
    repository="$(create_branch)"
    stage_mistake "${repository}"
    print_commit_outcome "${repository}" --message x > /dev/null

    assert_equals "a refused commit names the line" "1" "$(grep -c '^a.ts:1: debug-code: ' "${WORK_DIRECTORY}/output")"
}

# Prints a repo in which feature/other and feature/x change the same line, and feature/other adds a mistake.
create_conflict() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts "first"
    git -C "${repository}" switch --quiet --create feature/other
    echo "other" > "${repository}/a.ts"
    commit_unchecked "${repository}" theirs.ts "${BAD_LINE}"
    git -C "${repository}" switch --quiet feature/x
    echo "own" > "${repository}/a.ts"
    commit_unchecked "${repository}" own.ts
    echo "${repository}"
}

# Runs a git command that stops at the conflict, solves it, and prints the outcome of the commit.
print_outcome_after_conflict() {
    local repository="$1"
    shift
    git -C "${repository}" "$@" > /dev/null 2>&1 || true
    echo "both" > "${repository}/a.ts"
    git -C "${repository}" add --all
    print_commit_outcome "${repository}" --no-edit
}

test_other_commits() {
    local repository
    assert_equals "a merge with a conflict is not checked" "passes" "$(print_outcome_after_conflict "$(create_conflict)" merge feature/other)"
    assert_equals "a cherry-pick with a conflict is not checked" "passes" "$(print_outcome_after_conflict "$(create_conflict)" cherry-pick feature/other)"

    # The reverted commit had taken a mistake out, so the revert brings it back.
    repository="$(create_branch)"
    commit_unchecked "${repository}" old.ts "${BAD_LINE}"
    git -C "${repository}" rm --quiet old.ts
    commit_unchecked "${repository}" a.ts "first"
    echo "own" > "${repository}/a.ts"
    commit_unchecked "${repository}" own.ts
    assert_equals "a revert with a conflict is not checked" "passes" "$(print_outcome_after_conflict "${repository}" revert HEAD~1)"
}

test_branch_with_the_name_of_a_state() {
    local name repository
    repository="$(create_branch)"
    stage_mistake "${repository}"
    for name in CHERRY_PICK_HEAD MERGE_HEAD REVERT_HEAD; do
        git -C "${repository}" update-ref "refs/heads/${name}" HEAD
        assert_equals "a branch called ${name} does not switch the check off" "refused 1" "$(print_commit_outcome "${repository}" --message x)"
        git -C "${repository}" update-ref -d "refs/heads/${name}"
    done
}

# A git that knows the ref format reftable uses it here. An older one ignores the variable and keeps files.
test_other_commits_in_reftable() {
    export GIT_DEFAULT_REF_FORMAT=reftable
    local command
    for command in cherry-pick merge; do
        assert_equals "a ${command} with a conflict is not checked in a repo with reftable" "passes" \
            "$(print_outcome_after_conflict "$(create_conflict)" "${command}" feature/other)"
    done
    unset GIT_DEFAULT_REF_FORMAT
}

test_rebase() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts "${BAD_LINE}"
    run_on_develop "${repository}" commit_unchecked "${repository}" b.ts

    assert_equals "a rebase goes through" "passes" "$(print_outcome run_git_with_hooks -C "${repository}" rebase develop)"
}

test_worktree() {
    local repository
    repository="$(create_branch)"
    add_worktree "${repository}"
    stage_mistake "${repository}.worktree"

    assert_equals "a commit in a worktree is checked" "refused 1" "$(print_commit_outcome "${repository}.worktree" --message x)"
}

test_submodule() {
    local parent
    parent="$(create_repository_with_submodule)"
    stage_mistake "${parent}/child"

    assert_equals "a commit in a submodule is checked" "refused 1" "$(print_commit_outcome "${parent}/child" --message x)"
}

# Takes the name of one file of the skill, and prints how a commit with a mistake ends without it.
print_outcome_without() {
    local repository
    repository="$(create_branch)"
    stage_mistake "${repository}"
    run_without_file "$1" print_commit_outcome "${repository}" --message x
    grep -c '^WARNING: ' "${WORK_DIRECTORY}/output"
}

test_missing_parts() {
    local part
    for part in check-added-lines.awk check-dev-bible.sh run-hook.sh; do
        assert_equals "a commit goes through with a warning when ${part} is missing" "passes 1" "$(print_outcome_without "${part}" | paste -s -d ' ' -)"
    done
}

test_missing_shared_file() {
    print_outcome_without run-hook.sh > /dev/null

    assert_equals "the warning says that the repo's own hook is left out" "1" "$(grep -c "^WARNING: .* without the repo's own pre-commit hook" "${WORK_DIRECTORY}/output")"
}

test_repo_without_skill() {
    local repository
    repository="$(create_branch)"
    commit_deletion "${repository}" .claude
    stage_mistake "${repository}"
    assert_equals "a branch without the skill is checked, because develop has it" "refused 1" "$(print_commit_outcome "${repository}" --message x)"

    git -C "${repository}" push --quiet origin HEAD:develop
    assert_equals "a repo without the skill on develop is not checked" "passes" "$(print_commit_outcome "${repository}" --message x)"
}

test_repo_without_remote() {
    local repository
    repository="$(create_repository)"
    stage_mistake "${repository}"
    add_own_hook "${repository}" pre-commit 0

    assert_equals "a repo without a remote is not checked" "passes" "$(print_commit_outcome "${repository}" --message x)"
    assert_equals "a repo without a remote runs its own hook" "arguments: " "$(cat "${repository}.log")"
}

test_own_hook() {
    local repository
    repository="$(create_branch)"
    add_own_hook "${repository}" pre-commit 1
    add_worktree "${repository}"

    assert_equals "the repo's own hook can refuse" "refused 1" "$(print_commit_outcome "${repository}" --allow-empty --message x)"
    assert_equals "a worktree runs the repo's own hook" "refused 1" "$(print_commit_outcome "${repository}.worktree" --allow-empty --message x)"
}

test_own_hook_in_another_folder() {
    local repository
    repository="$(create_branch_with_husky_hook pre-commit 1)"
    mkdir "${repository}/folder"

    assert_equals "the repo's own hook runs from the folder in core.hooksPath" "refused 1" "$(print_commit_outcome "${repository}/folder" --allow-empty --message x)"
    assert_equals "git gave it what it gives a hook" "arguments: " "$(cat "${repository}.log")"
}

test_own_hook_that_links_to_ours() {
    local repository
    repository="$(create_branch)"
    mkdir -p "${repository}/.git/hooks"
    prepare_session
    ln -s "${SESSION_HOOKS_COPY}/hooks/pre-commit" "${repository}/.git/hooks/pre-commit"

    print_commit_outcome "${repository}" --quiet --allow-empty --message x > /dev/null

    assert_equals "an own hook that is a link to ours does not start again" "" "$(cat "${WORK_DIRECTORY}/output")"
}

run_tests
