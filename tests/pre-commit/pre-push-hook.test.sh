#!/usr/bin/env bash
# Tests the pre-push hook with real git, temporary repos and a remote in a folder.
set -euo pipefail

# shellcheck source=../library.sh
source "$(dirname "${BASH_SOURCE[0]}")/../library.sh"

readonly NO_COMMIT="0000000000000000000000000000000000000000"

mark_checked() {
    run_check "$1" --mark-checked > /dev/null
}

# Pushes with the hooks and prints the outcome.
push_outcome() {
    print_outcome git_with_hooks -C "$1" push --quiet origin "${@:2}"
}

# Commits to develop on the remote as another person would, and merges that into feature/x.
merge_develop() {
    local repository="$1"
    git -C "${repository}" switch --quiet develop
    commit_unchecked "${repository}" theirs.ts
    git -C "${repository}" push --quiet origin develop 2> /dev/null
    git -C "${repository}" switch --quiet feature/x
    git -C "${repository}" merge --quiet --no-edit develop
}

test_several_commits() {
    local repository
    repository="$(new_branch)"
    commit_unchecked "${repository}" a.ts
    commit_unchecked "${repository}" b.ts

    assert_equals "a new branch without a mark is refused" "refused 1" "$(push_outcome "${repository}" feature/x)"
    assert_equals "a refused push names the skill" "1" "$(grep -c 'Run the skill pre-commit' "${WORK_DIRECTORY}/output")"
    mark_checked "${repository}"
    assert_equals "one mark is enough for several commits" "passes" "$(push_outcome "${repository}" feature/x)"
    commit_unchecked "${repository}" c.ts
    assert_equals "a commit after the mark is refused" "refused 1" "$(push_outcome "${repository}" feature/x)"
}

test_amend() {
    local repository
    repository="$(new_branch)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"

    git -C "${repository}" commit --quiet --amend --message "another message"
    assert_equals "a new message needs no new check" "passes" "$(push_outcome "${repository}" feature/x)"
    echo "stop();" >> "${repository}/a.ts"
    git -C "${repository}" commit --quiet --all --amend --no-edit
    assert_equals "new content in an amend needs a new check" "refused 1" "$(push_outcome "${repository}" --force feature/x)"
}

test_merge_of_develop() {
    local repository
    repository="$(new_branch)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"

    merge_develop "${repository}"
    assert_equals "a merge of develop needs no new check" "passes" "$(push_outcome "${repository}" feature/x)"
    commit_unchecked "${repository}" b.ts
    merge_develop "${repository}"
    assert_equals "a merge does not hide a commit without a mark" "refused 1" "$(push_outcome "${repository}" feature/x)"
    mark_checked "${repository}"
    assert_equals "a mark on a merge counts for the commits below it" "passes" "$(push_outcome "${repository}" feature/x)"
}

test_merge_of_branch_that_no_remote_has() {
    local repository
    repository="$(new_branch)"
    git -C "${repository}" switch --quiet --create feature/other
    commit_unchecked "${repository}" other.ts
    git -C "${repository}" switch --quiet feature/x
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    git -C "${repository}" merge --quiet --no-edit feature/other

    assert_equals "a merge does not hide the unchecked commits of a branch that no remote has" "refused 1" "$(push_outcome "${repository}" feature/x)"
    mark_checked "${repository}"
    assert_equals "a mark on the merge covers both branches" "passes" "$(push_outcome "${repository}" feature/x)"
}

test_branch_without_own_commits() {
    assert_equals "a new branch without own commits passes" "passes" "$(push_outcome "$(new_branch)" feature/x)"
}

test_detached_head() {
    local repository
    repository="$(new_branch)"
    git -C "${repository}" switch --quiet --detach
    commit_unchecked "${repository}" a.ts

    assert_equals "a push of HEAD to a branch is checked" "refused 1" "$(push_outcome "${repository}" HEAD:refs/heads/feature/z)"
}

test_several_branches() {
    local repository
    repository="$(new_branch)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    git -C "${repository}" switch --quiet --create feature/y
    commit_unchecked "${repository}" b.ts

    assert_equals "one branch without a mark refuses the push" "refused 1" "$(push_outcome "${repository}" feature/y feature/x)"
    mark_checked "${repository}"
    assert_equals "the mark of the other branch still counts" "passes" "$(push_outcome "${repository}" feature/y feature/x)"
}

test_deleted_branch() {
    local repository
    repository="$(new_branch)"
    git -C "${repository}" push --quiet origin feature/x 2> /dev/null

    assert_equals "a deleted branch passes" "passes" "$(push_outcome "${repository}" --delete feature/x)"
    assert_equals "a deleted branch gives no warning" "0" "$(grep -c '^WARNING: ' "${WORK_DIRECTORY}/output")"
}

test_tag() {
    local repository
    repository="$(new_branch)"
    commit_unchecked "${repository}" a.ts
    git -C "${repository}" tag v0.0.1

    assert_equals "a tag passes" "passes" "$(push_outcome "${repository}" v0.0.1)"
}

test_worktree() {
    local repository
    repository="$(new_branch)"
    git -C "${repository}" worktree add --quiet -b feature/y "${repository}.worktree"
    # The same content on both sides, so that only the place of the mark makes a difference.
    commit_unchecked "${repository}.worktree" a.ts
    commit_unchecked "${repository}" a.ts

    mark_checked "${repository}.worktree"
    assert_equals "the mark of a worktree does not count in the main one" "refused 1" "$(push_outcome "${repository}" feature/x)"
    assert_equals "a worktree has its own mark" "passes" "$(push_outcome "${repository}.worktree" feature/y)"
}

test_submodule() {
    local parent child
    child="$(new_branch)"
    parent="$(new_branch)"
    git -C "${parent}" -c protocol.file.allow=always submodule --quiet add "${child}.remote" child
    git -C "${parent}" commit --quiet --message "child"
    git -C "${parent}/child" switch --quiet --create feature/y
    commit_unchecked "${parent}/child" a.ts

    mark_checked "${parent}"
    assert_equals "the mark of the parent does not count in the submodule" "refused 1" "$(push_outcome "${parent}/child" feature/y)"
    mark_checked "${parent}/child"
    assert_equals "a submodule has its own mark" "passes" "$(push_outcome "${parent}/child" feature/y)"
}

test_broken_check() {
    local repository
    repository="$(new_branch)"
    commit_unchecked "${repository}" a.ts
    prepare_session
    mv "${SESSION_HOOKS_COPY}/check-dev-bible.sh" "${WORK_DIRECTORY}/whole"
    echo "not-a-command" > "${SESSION_HOOKS_COPY}/check-dev-bible.sh"

    assert_equals "a push goes through when the check breaks" "passes" "$(push_outcome "${repository}" feature/x)"
    mv "${WORK_DIRECTORY}/whole" "${SESSION_HOOKS_COPY}/check-dev-bible.sh"
    assert_equals "a push warns when the check breaks" "1" "$(grep -c '^WARNING: the Dev Bible check broke (exit 127)' "${WORK_DIRECTORY}/output")"
}

test_missing_shared_file() {
    local repository
    repository="$(new_branch)"
    commit_unchecked "${repository}" a.ts
    prepare_session
    mv "${SESSION_HOOKS_COPY}/run-hook.sh" "${WORK_DIRECTORY}/missing"

    assert_equals "a push goes through when the hooks' shared file is missing" "passes" "$(push_outcome "${repository}" feature/x)"
    mv "${WORK_DIRECTORY}/missing" "${SESSION_HOOKS_COPY}/run-hook.sh"
    assert_equals "a push warns when the hooks' shared file is missing" "1" "$(grep -c '^WARNING: ' "${WORK_DIRECTORY}/output")"
}

test_own_hook() {
    local commit repository
    repository="$(new_branch)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    commit="$(git -C "${repository}" rev-parse HEAD)"
    add_own_hook "${repository}" pre-push 7

    assert_equals "the repo's own hook can refuse" "refused 1" "$(push_outcome "${repository}" feature/x)"
    assert_equals "the repo's own hook gets what git gives" \
        "arguments: origin ${repository}.remote|refs/heads/feature/x ${commit} refs/heads/feature/x ${NO_COMMIT}" \
        "$(paste -s -d '|' "${repository}.log")"
}

run_tests
