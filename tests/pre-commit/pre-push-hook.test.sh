#!/usr/bin/env bash
# Tests the pre-push hook with real git, temporary repos and a remote in a folder.
set -euo pipefail

# shellcheck source=../library.sh
source "$(dirname "${BASH_SOURCE[0]}")/../library.sh"

# Pushes with the hooks and prints the outcome.
print_push_outcome() {
    print_outcome run_git_with_hooks -C "$1" push --quiet origin "${@:2}"
}

# Commits to develop on the remote as another person would, and merges that into feature/x.
merge_develop() {
    local repository="$1"
    run_on_develop "${repository}" commit_unchecked "${repository}" theirs.ts
    git -C "${repository}" merge --quiet --no-edit develop
}

test_several_commits() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    commit_unchecked "${repository}" b.ts

    assert_equals "a new branch without a mark is refused" "refused 1" "$(print_push_outcome "${repository}" feature/x)"
    assert_equals "a refused push names the skill" "1" "$(grep -c 'Run the skill pre-commit' "${WORK_DIRECTORY}/output")"
    mark_checked "${repository}"
    assert_equals "one mark is enough for several commits" "passes" "$(print_push_outcome "${repository}" feature/x)"
    commit_unchecked "${repository}" c.ts
    assert_equals "a commit after the mark is refused" "refused 1" "$(print_push_outcome "${repository}" feature/x)"
}

test_push_below_a_mark() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    commit_unchecked "${repository}" b.ts
    mark_checked "${repository}"

    assert_equals "a mark covers a push that ends below it" "passes" "$(print_push_outcome "${repository}" HEAD~1:refs/heads/feature/x)"
}

test_local_ref_with_spaces() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    git -C "${repository}" commit --quiet --amend --message "fix 0 errors"

    assert_equals "a ref with a space and a zero is not taken for a deleted one" "refused 1" "$(print_push_outcome "${repository}" 'HEAD^{/fix 0 errors}:refs/heads/feature/x')"
    assert_equals "the refused push names the commit and the remote branch" "1" \
        "$(grep -c "^Not pushed: commit $(git -C "${repository}" rev-parse HEAD) on feature/x is not checked" "${WORK_DIRECTORY}/output")"
    mark_checked "${repository}"
    assert_equals "a ref with a space passes under a mark" "passes" "$(print_push_outcome "${repository}" 'HEAD^{/fix 0 errors}:refs/heads/feature/x')"
}

test_line_in_another_form() {
    local repository
    repository="$(create_branch)"

    assert_equals "a pushed ref in an unknown form is refused" "refused ${EXIT_REFUSED}" \
        "$(echo "refs/heads/feature/x 0 refs/heads/feature/x" | print_outcome run_check "${repository}" --pushed)"
}

test_mark_of_commit_that_is_gone() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    echo "${UNKNOWN_COMMIT}" >> "${repository}/.git/dev-bible-checked"

    assert_equals "a mark of a commit that git has cleaned up stops no push" "passes" "$(print_push_outcome "${repository}" feature/x)"
}

test_merge_of_unrelated_history() {
    local repository
    repository="$(create_branch)"
    git -C "${repository}" switch --quiet --orphan feature/orphan
    commit_unchecked "${repository}" orphan.ts
    # By hand, because this branch does not hold the script.
    git -C "${repository}" rev-parse HEAD > "${repository}/.git/dev-bible-checked"
    git -C "${repository}" switch --quiet feature/x
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    git -C "${repository}" merge --quiet --no-edit --allow-unrelated-histories feature/orphan

    assert_equals "a clean merge of an unrelated history needs no new check" "passes" "$(print_push_outcome "${repository}" feature/x)"
}

test_amend() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"

    git -C "${repository}" commit --quiet --amend --message "another message"
    assert_equals "a new message needs a new check" "refused 1" "$(print_push_outcome "${repository}" feature/x)"
    mark_checked "${repository}"
    assert_equals "a mark after the amend is enough" "passes" "$(print_push_outcome "${repository}" feature/x)"
    echo "stop();" >> "${repository}/a.ts"
    git -C "${repository}" commit --quiet --all --amend --no-edit
    assert_equals "new content in an amend needs a new check" "refused 1" "$(print_push_outcome "${repository}" --force feature/x)"
}

test_commit_and_revert_after_mark() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    commit_unchecked "${repository}" b.ts
    git -C "${repository}" revert --no-edit HEAD > /dev/null

    assert_equals "a commit and its revert after the mark are refused" "refused 1" "$(print_push_outcome "${repository}" feature/x)"
}

test_key_under_a_mark() {
    local repository
    repository="$(create_branch_with_removed_key)"
    # By hand, because the script gives such a branch no mark.
    git -C "${repository}" rev-parse HEAD > "${repository}/.git/dev-bible-checked"

    assert_equals "a push with a key is refused also with a mark" "refused 1" "$(print_push_outcome "${repository}" feature/x)"
    assert_equals "the refusal of a key names its commit" "1" \
        "$(grep -c "^commit $(git -C "${repository}" rev-parse HEAD~1): a.txt:1: secret: " "${WORK_DIRECTORY}/output")"
    assert_equals "the refusal does not print the key" "0" "$(grep -c "${FAKE_LETTERS}" "${WORK_DIRECTORY}/output")"
}

test_commit_from_another_remote() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    git init --quiet --bare "${repository}.backup"
    git -C "${repository}" remote add backup "${repository}.backup"
    git -C "${repository}" push --quiet backup feature/x 2> /dev/null

    assert_equals "a commit that only another remote has is refused" "refused 1" "$(print_push_outcome "${repository}" feature/x)"
}

test_branch_without_the_skill() {
    local repository
    repository="$(create_branch)"
    commit_deletion "${repository}" .claude
    commit_unchecked "${repository}" a.ts
    print_push_outcome "${repository}" feature/x > /dev/null

    assert_equals "the refusal says where a branch without the skill reads it" "1" \
        "$(grep -c "A branch without .claude/skills/pre-commit needs no merge: 'git show refs/remotes/origin/develop:.claude/skills/pre-commit/SKILL.md'" "${WORK_DIRECTORY}/output")"
}

test_merge_of_develop() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"

    merge_develop "${repository}"
    assert_equals "a merge of develop needs no new check" "passes" "$(print_push_outcome "${repository}" feature/x)"
    commit_unchecked "${repository}" b.ts
    merge_develop "${repository}"
    assert_equals "a merge does not hide a commit without a mark" "refused 1" "$(print_push_outcome "${repository}" feature/x)"
    mark_checked "${repository}"
    assert_equals "a mark on a merge counts for the commits below it" "passes" "$(print_push_outcome "${repository}" feature/x)"
}

test_merge_of_branch_that_no_remote_has() {
    local repository
    repository="$(create_branch)"
    git -C "${repository}" switch --quiet --create feature/other
    commit_unchecked "${repository}" other.ts
    git -C "${repository}" switch --quiet feature/x
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    git -C "${repository}" merge --quiet --no-edit feature/other

    assert_equals "a merge does not hide the unchecked commits of a branch that no remote has" "refused 1" "$(print_push_outcome "${repository}" feature/x)"
    mark_checked "${repository}"
    assert_equals "a mark on the merge covers both branches" "passes" "$(print_push_outcome "${repository}" feature/x)"
}

# Prints a new repo in which develop, also on the remote, and feature/x hold the same file a.ts.
create_branch_with_shared_file() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts "first"
    git -C "${repository}" push --quiet origin feature/x:develop 2> /dev/null
    git -C "${repository}" branch --quiet --force develop feature/x
    echo "${repository}"
}

# Prints a repo whose feature/x has a mark and then a merge of develop that was not finished: both changed a.ts.
create_unfinished_merge() {
    local repository
    repository="$(create_branch_with_shared_file)"
    echo "own" > "${repository}/a.ts"
    commit_unchecked "${repository}" own.ts
    mark_checked "${repository}"
    run_on_develop "${repository}" commit_unchecked "${repository}" a.ts "theirs"
    git -C "${repository}" merge develop > /dev/null 2>&1 || true
    echo "${repository}"
}

test_merge_with_conflict() {
    local repository
    repository="$(create_unfinished_merge)"
    echo "both" > "${repository}/a.ts"
    git -C "${repository}" commit --quiet --all --no-edit

    assert_equals "a merge with a resolved conflict needs a new check" "refused 1" "$(print_push_outcome "${repository}" feature/x)"
    assert_equals "the refusal names the merge commit" "1" \
        "$(grep -c "^Not pushed: merge commit $(git -C "${repository}" rev-parse HEAD) on feature/x is not checked" "${WORK_DIRECTORY}/output")"
    mark_checked "${repository}"
    assert_equals "a mark on a merge with a resolved conflict is enough" "passes" "$(print_push_outcome "${repository}" feature/x)"
}

test_merge_with_manual_change() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    run_on_develop "${repository}" commit_unchecked "${repository}" theirs.ts
    merge_with_line "${repository}" b.ts "run();" develop

    assert_equals "a merge with a manual change needs a new check" "refused 1" "$(print_push_outcome "${repository}" feature/x)"
    mark_checked "${repository}"
    assert_equals "a mark on a merge with a manual change is enough" "passes" "$(print_push_outcome "${repository}" feature/x)"
}

# The merge keeps a file that develop deleted. No line differs, but somebody chose it.
test_merge_that_keeps_deleted_file() {
    local repository
    repository="$(create_branch_with_shared_file)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    run_on_develop "${repository}" commit_deletion "${repository}" a.ts
    git -C "${repository}" merge develop > /dev/null 2>&1 || true
    git -C "${repository}" add a.ts
    git -C "${repository}" commit --quiet --no-edit

    assert_equals "a merge that keeps a deleted file needs a new check" "refused 1" "$(print_push_outcome "${repository}" feature/x)"
}

# The script repeats only the merge of the first two.
test_merge_of_three_commits() {
    local branch repository
    repository="$(create_three_branches)"
    for branch in feature/one feature/two feature/x; do
        git -C "${repository}" switch --quiet "${branch}"
        mark_checked "${repository}"
    done
    git -C "${repository}" merge --quiet --no-edit feature/one feature/two > /dev/null

    assert_equals "a merge of three commits needs a new check" "refused 1" "$(print_push_outcome "${repository}" feature/x)"
    assert_equals "the refusal of a merge of three commits names the reason" "1" "$(grep -c '^Not pushed: merge commit .* joins three or more commits' "${WORK_DIRECTORY}/output")"
}

test_merge_that_git_cannot_show() {
    local first_version repository
    repository="$(create_unfinished_merge)"
    git -C "${repository}" commit --quiet --all --no-edit
    # Git needs the version before the two changes to repeat the merge.
    first_version="$(git -C "${repository}" rev-parse "$(git -C "${repository}" merge-base HEAD^1 HEAD^2):a.ts")"
    rm -f "${repository}/.git/objects/${first_version:0:2}/${first_version:2}"

    assert_equals "a push is refused when git cannot show a merge" "refused 1" "$(print_push_outcome "${repository}" feature/x)"
    assert_equals "the refusal says that the check broke" "1" "$(grep -c '^Not pushed: the Dev Bible check broke (exit 128)' "${WORK_DIRECTORY}/output")"
}

test_branch_without_own_commits() {
    assert_equals "a new branch without own commits passes" "passes" "$(print_push_outcome "$(create_branch)" feature/x)"
}

test_detached_head() {
    local repository
    repository="$(create_branch)"
    git -C "${repository}" switch --quiet --detach
    commit_unchecked "${repository}" a.ts

    assert_equals "a push of HEAD to a branch is checked" "refused 1" "$(print_push_outcome "${repository}" HEAD:refs/heads/feature/z)"
}

test_several_branches() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    git -C "${repository}" switch --quiet --create feature/y develop
    commit_unchecked "${repository}" b.ts

    assert_equals "one branch without a mark refuses the push" "refused 1" "$(print_push_outcome "${repository}" feature/y feature/x)"
    mark_checked "${repository}"
    assert_equals "the mark of the other branch still counts" "passes" "$(print_push_outcome "${repository}" feature/y feature/x)"
}

test_deleted_branch() {
    local repository
    repository="$(create_branch)"
    git -C "${repository}" push --quiet origin feature/x 2> /dev/null

    assert_equals "a deleted branch passes" "passes" "$(print_push_outcome "${repository}" --delete feature/x)"
    assert_equals "a deleted branch gives no warning" "0" "$(grep -c '^WARNING: ' "${WORK_DIRECTORY}/output")"
}

# Pushes to this ref with the hooks and prints the outcome, and whether the refusal names the owner.
print_push_to_ref_of_owner() {
    local outcome
    outcome="$(print_push_outcome "$1" "$2")"
    echo "${outcome}, $(grep -c "^Not pushed: ${2#*:} belongs to the owner" "${WORK_DIRECTORY}/output")"
}

test_refs_of_the_owner() {
    local ref repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    git -C "${repository}" tag --annotate --message "first" v0.0.1

    assert_equals "a tag on a public commit is refused" "refused 1, 1" "$(print_push_to_ref_of_owner "${repository}" refs/remotes/origin/develop:refs/tags/v0.0.2)"
    assert_equals "an annotated tag on a checked commit is refused" "refused 1, 1" "$(print_push_to_ref_of_owner "${repository}" v0.0.1:refs/tags/v0.0.1)"
    for ref in refs/heads/develop refs/heads/main; do
        assert_equals "a checked commit straight to ${ref} is refused" "refused 1, 1" "$(print_push_to_ref_of_owner "${repository}" "HEAD:${ref}")"
    done
    assert_equals "a branch whose name only starts like develop passes" "passes" "$(print_push_outcome "${repository}" HEAD:refs/heads/develop-tools)"

    git -C "${repository}" push --quiet origin v0.0.1 HEAD:refs/heads/main 2> /dev/null
    for ref in refs/heads/main refs/tags/v0.0.1; do
        assert_equals "a push that deletes ${ref} is refused" "refused 1, 1" "$(print_push_to_ref_of_owner "${repository}" ":${ref}")"
    done
}

test_file_as_branch() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts

    assert_equals "a push of a single file is refused" "refused 1" "$(print_push_outcome "${repository}" HEAD:a.ts:refs/heads/feature/x)"
    assert_equals "our hook refused that push" "1" "$(grep -c "^Not pushed: the Dev Bible check broke" "${WORK_DIRECTORY}/output")"
}

test_worktree() {
    local repository
    repository="$(create_branch)"
    add_worktree "${repository}"
    # The same commit on both sides, so that only the place of the mark makes a difference.
    commit_unchecked "${repository}.worktree" a.ts
    commit_unchecked "${repository}" a.ts
    assert_equals "both sides have the same commit" "$(git -C "${repository}.worktree" rev-parse HEAD)" "$(git -C "${repository}" rev-parse HEAD)"

    mark_checked "${repository}.worktree"
    assert_equals "the mark of a worktree does not count in the main one" "refused 1" "$(print_push_outcome "${repository}" feature/x)"
    assert_equals "a worktree has its own mark" "passes" "$(print_push_outcome "${repository}.worktree" feature/y)"
}

test_submodule() {
    local parent
    parent="$(create_repository_with_submodule)"
    git -C "${parent}/child" switch --quiet --create feature/y
    commit_unchecked "${parent}/child" a.ts

    # By hand, because only the commit of the submodule would count if both had one file.
    git -C "${parent}/child" rev-parse HEAD > "${parent}/.git/dev-bible-checked"
    assert_equals "the mark of the parent does not count in the submodule" "refused 1" "$(print_push_outcome "${parent}/child" feature/y)"
    mark_checked "${parent}/child"
    assert_equals "a submodule has its own mark" "passes" "$(print_push_outcome "${parent}/child" feature/y)"
}

test_missing_parts() {
    local file repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    for file in check-added-lines.awk check-dev-bible.sh run-hook.sh; do
        assert_equals "a push is refused when ${file} is missing, also with a mark" "refused 1" \
            "$(run_without_file "${file}" print_push_outcome "${repository}" feature/x)"
        # Each awk has words of its own for a missing file, so only the name is looked for.
        assert_equals "the refusal names the missing ${file}" "yes" "$(grep -q "/${file}" "${WORK_DIRECTORY}/output" && echo "yes" || echo "no")"
        assert_equals "the refusal without ${file} names the way out" "1" "$(grep -c '^Not pushed: .* The owner can push from a terminal of their own' "${WORK_DIRECTORY}/output")"
    done
    assert_equals "the same push passes when nothing is missing" "passes" "$(print_push_outcome "${repository}" feature/x)"
}

test_missing_parts_in_repo_without_skill() {
    local file repository
    for file in check-dev-bible.sh run-hook.sh; do
        repository="$(create_branch)"
        commit_deletion "${repository}" .claude
        git -C "${repository}" push --quiet origin feature/x:develop 2> /dev/null
        commit_unchecked "${repository}" a.ts
        assert_equals "a repo without the skill on develop pushes freely when ${file} is missing" "passes" \
            "$(run_without_file "${file}" print_push_outcome "${repository}" feature/x)"
    done
    # The output of the last push, without run-hook.sh.
    assert_equals "the warning says that the repo's own hook is left out" "1" "$(grep -c "^WARNING: .* without the repo's own pre-push hook" "${WORK_DIRECTORY}/output")"
}

test_clone_that_knows_only_main() {
    local clone
    clone="$(create_shallow_clone)"
    commit_unchecked "${clone}" b.ts

    assert_equals "such a clone does not know develop" "no" "$(git -C "${clone}" rev-parse --verify --quiet refs/remotes/origin/develop > /dev/null && echo "yes" || echo "no")"
    assert_equals "a push from such a clone is refused without a mark" "refused 1" "$(print_push_outcome "${clone}" HEAD:refs/heads/feature/y)"
    assert_equals "the refusal says how to get develop" "1" "$(grep -cF "git fetch origin '+refs/heads/*:refs/remotes/origin/*'" "${WORK_DIRECTORY}/output")"
    assert_equals "a push from such a clone is refused when run-hook.sh is missing" "refused 1" \
        "$(run_without_file run-hook.sh print_push_outcome "${clone}" HEAD:refs/heads/feature/y)"
    mark_checked "${clone}"
    assert_equals "a push from such a clone passes under a mark" "passes" "$(print_push_outcome "${clone}" HEAD:refs/heads/feature/y)"
}

test_own_hook() {
    local commit repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    mark_checked "${repository}"
    commit="$(git -C "${repository}" rev-parse HEAD)"
    add_own_hook "${repository}" pre-push 7

    assert_equals "the repo's own hook can refuse" "refused 1" "$(print_push_outcome "${repository}" feature/x)"
    assert_equals "the repo's own hook gets what git gives" \
        "arguments: origin ${repository}.remote|refs/heads/feature/x ${commit} refs/heads/feature/x ${NO_COMMIT}" \
        "$(paste -s -d '|' "${repository}.log")"
}

run_tests
