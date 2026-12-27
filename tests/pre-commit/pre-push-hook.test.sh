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

# Prints a new repo in which develop, also on the remote, and feature/x hold the same file a.ts.
new_branch_with_shared_file() {
    local repository
    repository="$(new_branch)"
    commit_unchecked "${repository}" a.ts "first"
    git -C "${repository}" push --quiet origin feature/x:develop 2> /dev/null
    git -C "${repository}" branch --quiet --force develop feature/x
    echo "${repository}"
}

# Prints a repo whose feature/x has a mark and then a merge of develop that was not finished: both changed a.ts.
new_unfinished_merge() {
    local repository
    repository="$(new_branch_with_shared_file)"
    echo "own" > "${repository}/a.ts"
    commit_unchecked "${repository}" own.ts
    mark_checked "${repository}"
    git -C "${repository}" switch --quiet develop
    echo "theirs" > "${repository}/a.ts"
    commit_unchecked "${repository}" theirs.ts
    git -C "${repository}" push --quiet origin develop 2> /dev/null
    git -C "${repository}" switch --quiet feature/x
    git -C "${repository}" merge develop > /dev/null 2>&1 || true
    echo "${repository}"
}

test_merge_with_conflict() {
    local repository
    repository="$(new_unfinished_merge)"
    echo "both" > "${repository}/a.ts"
    git -C "${repository}" commit --quiet --all --no-edit

    assert_equals "a merge with a resolved conflict needs a new check" "refused 1" "$(push_outcome "${repository}" feature/x)"
    assert_equals "the refusal names the merge commit" "1" \
        "$(grep -c "^Not pushed: merge commit $(git -C "${repository}" rev-parse HEAD) on feature/x is not checked" "${WORK_DIRECTORY}/output")"
    mark_checked "${repository}"
    assert_equals "a mark on a merge with a resolved conflict is enough" "passes" "$(push_outcome "${repository}" feature/x)"
}

test_merge_with_manual_change() {
    local repository
    repository="$(new_branch)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    git -C "${repository}" switch --quiet develop
    commit_unchecked "${repository}" theirs.ts
    git -C "${repository}" push --quiet origin develop 2> /dev/null
    git -C "${repository}" switch --quiet feature/x
    git -C "${repository}" merge --quiet --no-commit develop 2> /dev/null
    commit_unchecked "${repository}" b.ts

    assert_equals "a merge with a manual change needs a new check" "refused 1" "$(push_outcome "${repository}" feature/x)"
    mark_checked "${repository}"
    assert_equals "a mark on a merge with a manual change is enough" "passes" "$(push_outcome "${repository}" feature/x)"
}

# The merge keeps a file that develop deleted. No line differs, but somebody chose it.
test_merge_that_keeps_deleted_file() {
    local repository
    repository="$(new_branch_with_shared_file)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    git -C "${repository}" switch --quiet develop
    git -C "${repository}" rm --quiet a.ts
    commit_unchecked "${repository}" theirs.ts "theirs"
    git -C "${repository}" push --quiet origin develop 2> /dev/null
    git -C "${repository}" switch --quiet feature/x
    git -C "${repository}" merge develop > /dev/null 2>&1 || true
    git -C "${repository}" add a.ts
    git -C "${repository}" commit --quiet --no-edit

    assert_equals "a merge that keeps a deleted file needs a new check" "refused 1" "$(push_outcome "${repository}" feature/x)"
}

# Git cannot repeat such a merge, so nobody can say that it is clean.
test_merge_of_three_commits() {
    local name repository
    repository="$(new_branch)"
    for name in one two; do
        git -C "${repository}" switch --quiet --create "feature/${name}" develop
        commit_unchecked "${repository}" "${name}.ts"
        mark_checked "${repository}"
    done
    git -C "${repository}" switch --quiet feature/x
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    git -C "${repository}" merge --quiet --no-edit feature/one feature/two > /dev/null

    assert_equals "a merge of three commits needs a new check" "refused 1" "$(push_outcome "${repository}" feature/x)"
    assert_equals "the refusal of a merge of three commits names the merge" "1" "$(grep -c '^Not pushed: merge commit ' "${WORK_DIRECTORY}/output")"
}

test_merge_that_git_cannot_show() {
    local first_version repository
    repository="$(new_unfinished_merge)"
    git -C "${repository}" commit --quiet --all --no-edit
    # Git needs the version before the two changes to repeat the merge.
    first_version="$(git -C "${repository}" rev-parse "$(git -C "${repository}" merge-base HEAD^1 HEAD^2):a.ts")"
    rm -f "${repository}/.git/objects/${first_version:0:2}/${first_version:2}"

    assert_equals "a push is refused when git cannot show a merge" "refused 1" "$(push_outcome "${repository}" feature/x)"
    assert_equals "the refusal says that the check broke" "1" "$(grep -c '^Not pushed: the Dev Bible check broke (exit 128)' "${WORK_DIRECTORY}/output")"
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

# Takes a repo and the name of one file of the skill, and prints how a push without that file ends.
outcome_without() {
    local repository="$1"
    local file="$2"
    prepare_session
    mv "${SESSION_HOOKS_COPY}/${file}" "${WORK_DIRECTORY}/missing"
    push_outcome "${repository}" feature/x
    mv "${WORK_DIRECTORY}/missing" "${SESSION_HOOKS_COPY}/${file}"
}

test_missing_parts() {
    local file repository
    repository="$(new_branch)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    for file in check-dev-bible.sh run-hook.sh; do
        assert_equals "a push is refused when ${file} is missing, also with a mark" "refused 1" "$(outcome_without "${repository}" "${file}")"
        assert_equals "the refusal names the missing ${file}" "1" "$(grep -c "/${file}: No such file" "${WORK_DIRECTORY}/output")"
        assert_equals "the refusal without ${file} names the way out" "1" "$(grep -c '^Not pushed: .* The owner can push from a terminal of their own' "${WORK_DIRECTORY}/output")"
    done
    assert_equals "the same push passes when nothing is missing" "passes" "$(push_outcome "${repository}" feature/x)"
}

test_missing_parts_in_repo_without_skill() {
    local file repository
    for file in check-dev-bible.sh run-hook.sh; do
        repository="$(new_branch)"
        git -C "${repository}" rm -r --quiet .claude
        git -C "${repository}" commit --quiet --message "no skill"
        git -C "${repository}" push --quiet origin feature/x:develop 2> /dev/null
        commit_unchecked "${repository}" a.ts
        assert_equals "a repo without the skill on develop pushes freely when ${file} is missing" "passes" "$(outcome_without "${repository}" "${file}")"
    done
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
