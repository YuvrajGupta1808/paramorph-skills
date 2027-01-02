#!/usr/bin/env bash
# Tests how a session gets the git hooks, by running the command of settings.json.
set -euo pipefail

# shellcheck source=../library.sh
source "$(dirname "${BASH_SOURCE[0]}")/../library.sh"

readonly COPIED_FILES="check-added-lines.awk check-dev-bible.sh hooks/pre-commit hooks/pre-push run-hook.sh"

list_copy() {
    (cd "$1/.git/${HOOKS_COPY_NAME}" && find . ! -type d | sed 's|^\./||' | sort | paste -s -d ' ' -)
}

test_clone_that_knows_only_main() {
    local clone
    clone="$(create_shallow_clone)"
    commit_unchecked "${clone}" b.ts

    assert_equals "a start in a clone that knows only main prints nothing" "" "$(start_session "${clone}" "${clone}.environment")"
    assert_equals "such a clone gets every file of the copy" "${COPIED_FILES}" "$(list_copy "${clone}")"
    assert_equals "a push from a session in such a clone is refused without a mark" "refused 1" \
        "$(print_outcome run_in_session "${clone}.environment" git -C "${clone}" push --quiet origin HEAD:refs/heads/feature/y)"
}

# Changes a file of the skill in the work tree so that it would tell when it runs.
replace_with_foreign_file() {
    local repository="$1"
    local path="${repository}/${INSTALLED_SKILL}/$2"
    printf '#!/bin/sh\necho "%s" >> "%s.foreign"\n' "$2" "${repository}" > "${path}"
    chmod +x "${path}"
}

test_start() {
    local repository
    repository="$(create_branch)"

    assert_equals "a start prints nothing when the hooks are on" "" "$(start_session "${repository}" "${repository}.environment")"
    assert_equals "git gets the path of the copy" "$(cd "${repository}" && pwd -P)/.git/${HOOKS_COPY_NAME}/hooks" \
        "$(run_in_session "${repository}.environment" git config core.hooksPath)"
    assert_equals "the copy holds the known files and nothing else" "${COPIED_FILES}" "$(list_copy "${repository}")"
    assert_equals "a start leaves the repo as it was" "" "$(git -C "${repository}" status --porcelain)"
}

test_second_start() {
    local repository
    repository="$(create_branch)"
    start_session "${repository}" "${repository}.environment"
    touch "${repository}/.git/${HOOKS_COPY_NAME}/hooks/post-checkout"
    echo "old" > "${repository}/.git/${HOOKS_COPY_NAME}/run-hook.sh"
    start_session "${repository}" "${repository}.environment"

    assert_equals "a resumed session gets the setting once" "1" "$(grep -c '' "${repository}.environment")"
    assert_equals "a file from an older copy goes away" "${COPIED_FILES}" "$(list_copy "${repository}")"
    assert_equals "an old file is replaced" "same" \
        "$(cmp -s "${repository}/.git/${HOOKS_COPY_NAME}/run-hook.sh" "${repository}/${INSTALLED_SKILL}/run-hook.sh" && echo "same")"
    assert_equals "a start leaves no temporary folder" "${HOOKS_COPY_NAME}" "$(cd "${repository}/.git" && echo "${HOOKS_COPY_NAME}"*)"
}

test_settings_that_are_there_already() {
    local repository
    repository="$(create_branch)"
    start_session "${repository}" "${repository}.environment"

    assert_equals "a setting from before stays" "kept" \
        "$(GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.nickname GIT_CONFIG_VALUE_0=kept run_in_session "${repository}.environment" git config user.nickname)"
    assert_equals "the path comes after a path from before" "$(run_in_session "${repository}.environment" git config core.hooksPath)" \
        "$(GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=other run_in_session "${repository}.environment" git config core.hooksPath)"
}

# Starts a session in a repo and prints how many warnings name hooks in this folder.
count_warnings_of_hooks_in() {
    start_session "$1" "$1.environment" | grep -c "^WARNING: of the git hooks in $2, only pre-commit and pre-push run " || true
}

test_repo_with_its_own_hooks_path() {
    local repository
    repository="$(create_branch_with_husky_hook commit-msg 0)"

    assert_equals "a start names the folder of the hooks that it hides" "1" "$(count_warnings_of_hooks_in "${repository}" .husky)"
    assert_equals "our hooks are on all the same" "$(cd "${repository}" && pwd -P)/.git/${HOOKS_COPY_NAME}/hooks" \
        "$(run_in_session "${repository}.environment" git -C "${repository}" config core.hooksPath)"
    assert_equals "a start inside a session warns too" "1" "$(run_in_session "${repository}.environment" count_warnings_of_hooks_in "${repository}" .husky)"
}

test_repo_with_husky_9() {
    local name repository
    repository="$(create_branch)"
    mkdir -p "${repository}/.husky/_"
    for name in commit-msg pre-commit; do
        echo "#!/usr/bin/env sh" > "${repository}/.husky/_/${name}"
        chmod +x "${repository}/.husky/_/${name}"
    done
    echo "npm test" > "${repository}/.husky/pre-commit"
    git -C "${repository}" config core.hooksPath .husky/_

    assert_equals "a file of husky for a hook that the repo does not use gives no warning" "" "$(start_session "${repository}" "${repository}.environment")"
    echo "npm run lint" > "${repository}/.husky/commit-msg"
    assert_equals "a hook that the repo has through husky 9 gives the warning" "1" "$(count_warnings_of_hooks_in "${repository}" .husky/_)"
}

test_repo_with_hooks_in_the_git_directory() {
    local repository
    repository="$(create_branch)"
    add_own_hook "${repository}" pre-commit 0
    add_own_hook "${repository}" pre-push 0
    add_own_hook "${repository}" commit-msg.sample 0
    assert_equals "a start does not warn of hooks that run or of samples" "" "$(start_session "${repository}" "${repository}.environment")"
    add_own_hook "${repository}" commit-msg 0
    assert_equals "a start warns of another hook in .git/hooks" "1" "$(count_warnings_of_hooks_in "${repository}" .git/hooks)"
}

test_path_with_special_characters() {
    local repository
    repository="${WORK_DIRECTORY}/it's a \$repo"
    mv "$(create_branch)" "${repository}"
    start_session "${repository}" "${repository}.environment"

    assert_equals "a folder with a space, a quote and a dollar sign works" "yes" \
        "$([ -x "$(run_in_session "${repository}.environment" git config core.hooksPath)/pre-commit" ] && echo "yes")"
}

test_worktree() {
    local repository
    repository="$(create_branch)"
    add_worktree "${repository}"
    start_session "${repository}.worktree" "${repository}.environment"

    assert_equals "a session in a worktree uses the copy of the repo" "${COPIED_FILES}" "$(list_copy "${repository}")"
}

test_branch_with_its_own_hooks() {
    local file
    local repository
    repository="$(create_branch)"
    start_session "${repository}" "${repository}.environment"
    git -C "${repository}" switch --quiet --create foreign
    for file in check-dev-bible.sh hooks/post-checkout hooks/pre-commit hooks/pre-push run-hook.sh switch-on.sh; do
        replace_with_foreign_file "${repository}" "${file}"
    done
    git -C "${repository}" add --all
    git -C "${repository}" commit --quiet --message "foreign hooks"
    git -C "${repository}" switch --quiet feature/x

    run_in_session "${repository}.environment" git -C "${repository}" switch --quiet foreign
    echo "debugger;" > "${repository}/a.ts"
    git -C "${repository}" add a.ts
    assert_equals "our hook checks a commit on a branch with other hooks" "refused 1" \
        "$(print_outcome run_in_session "${repository}.environment" git -C "${repository}" commit --message x)"
    start_session "${repository}" "${repository}.environment"
    assert_equals "a start on that branch copies the files of develop" "$(git -C "${repository}" show "feature/x:${INSTALLED_SKILL}/run-hook.sh")" \
        "$(cat "${repository}/.git/${HOOKS_COPY_NAME}/run-hook.sh")"
    assert_equals "nothing that the branch brings has run" "no" "$([ -e "${repository}.foreign" ] && echo "yes" || echo "no")"
}

test_local_branch_with_the_name_of_the_remote_one() {
    local repository
    repository="$(create_branch)"
    replace_with_foreign_file "${repository}" switch-on.sh
    replace_with_foreign_file "${repository}" hooks/pre-commit
    git -C "${repository}" commit --quiet --all --message "foreign hooks"
    git -C "${repository}" branch origin/develop
    start_session "${repository}" "${repository}.environment"

    assert_equals "a local branch called origin/develop brings no script" "no" "$([ -e "${repository}.foreign" ] && echo "yes" || echo "no")"
    assert_equals "a local branch called origin/develop brings no hook" "0" "$(grep -c foreign "${repository}/.git/${HOOKS_COPY_NAME}/hooks/pre-commit")"
}

# Prints how a session starts in this repo: the number of lines, how many of them warn, and its settings.
describe_failed_start() {
    local repository="$1"
    start_session "${repository}" "${repository}.environment" > "${repository}.output" 2>&1 || echo "failed"
    echo "$(grep -c '' "${repository}.output") line, $(grep -c '^WARNING: ' "${repository}.output") warning, environment: $(cat "${repository}.environment" 2> /dev/null || true)"
}

# Leaves develop with half a skill.
delete_hook_on_develop() {
    commit_deletion "$1" "${INSTALLED_SKILL}/hooks/pre-push"
    git -C "$1" push --quiet origin HEAD:develop 2> /dev/null
}

test_develop_without_the_skill() {
    local repository
    assert_equals "a repo without a remote starts with one warning" "1 line, 1 warning, environment: " "$(describe_failed_start "$(create_repository)")"

    repository="$(create_branch)"
    delete_hook_on_develop "${repository}"
    assert_equals "a skill without one of its files starts with one warning" "1 line, 1 warning, environment: " "$(describe_failed_start "${repository}")"
}

test_failed_start_of_a_resumed_session() {
    local repository
    repository="$(create_branch)"
    start_session "${repository}" "${repository}.environment"
    delete_hook_on_develop "${repository}"
    commit_unchecked "${repository}" a.ts

    assert_equals "a start that fails warns" "1" "$(start_session "${repository}" "${repository}.environment" 2>&1 | grep -c '^WARNING: ')"
    assert_equals "a start that fails keeps the whole old copy" "${COPIED_FILES}" "$(list_copy "${repository}")"
    assert_equals "a push without a mark is still refused after a start that fails" "refused 1" \
        "$(print_outcome run_in_session "${repository}.environment" git -C "${repository}" push --quiet origin feature/x)"
    assert_equals "our hook refused that push" "1" "$(grep -c "^Not pushed: commit $(git -C "${repository}" rev-parse HEAD) " "${WORK_DIRECTORY}/output")"
}

run_tests
