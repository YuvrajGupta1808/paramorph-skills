#!/usr/bin/env bash
# Checks what a branch adds against the rules of the Dev Bible that a script can judge, and
# remembers which commits the skill has checked. Runs with bash 3.2 and with the awk of macOS and Linux.
#
# Usage: check-dev-bible.sh --branch <base>    checks what the branch adds since it left base, and each of its commits for keys
#        check-dev-bible.sh --mark-checked     marks the newest commit and all below it as checked
#        check-dev-bible.sh --pushed           reads git's pre-push lines and refuses a key, an .env file, a commit that no
#                                              mark covers, every tag, and a push straight to develop or main
#        check-dev-bible.sh --staged           checks what the next commit adds
#
# It exits with 0 when all is well and with 3 when it refuses. Any other code means that it broke.
set -euo pipefail

# git push sends the original objects, so what "git replace" puts in their place must not be read.
export GIT_NO_REPLACE_OBJECTS=1

# First, because the next line needs it.
SKILL_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SKILL_DIRECTORY
readonly ADDED_LINES_PROGRAM="${SKILL_DIRECTORY}/check-added-lines.awk"
# A catch block in C# that lost its body needs three lines above the change, when the catch, its filter
# and its brace have a line each.
readonly CONTEXT_LINES=3
# Not 1, the code that bash and git give for faults of their own.
readonly EXIT_REFUSED=3
readonly EXIT_USAGE=2
readonly HOW_TO_CHECK="Run the skill pre-commit on this branch, then push again. A branch without .claude/skills/pre-commit needs no merge: 'git show refs/remotes/origin/develop:.claude/skills/pre-commit/SKILL.md' prints the skill. When git does not know that name, run this first: git fetch origin '+refs/heads/*:refs/remotes/origin/*'"
readonly KEY_ADVICE="A key or an .env file stays in the commit that added it, also when a later commit takes it out. Section 3 of the skill pre-commit says how to get rid of that commit."
readonly MARK_FILE_NAME="dev-bible-checked"
# What origin has is public already. Another remote can be a folder on this computer.
readonly PUBLIC_COMMITS="--remotes=origin"
# The commits and the remote ref of a line from git, counted from its end, because the local ref before
# them stands there as it was typed and can hold spaces, as in "HEAD@{1 hour ago}".
readonly PUSHED_REF_PATTERN='^.+ ([0-9a-f]{40,64}) ([^ ]+) [0-9a-f]{40,64}$'

# The mark lies in the git directory, so each worktree and submodule has its own and none is committed.
print_mark_path() {
    git rev-parse --git-path "${MARK_FILE_NAME}"
}

# Takes diff-index or diff-tree with its arguments. Unlike "git diff", these two ignore most of a
# person's own diff settings, and the two that count are set here, so the format is always the same.
# It shows a file also when .gitattributes hides its diff, and leaves out one that is only announced
# with "git add --intent-to-add", because no commit holds that yet.
print_diff() {
    git -c core.quotePath=false -c diff.suppressBlankEmpty=false "$@" --find-renames --ita-invisible-in-index --text
}

# Prints the names a TODO may give for a plan that is still active: with its number and without.
list_active_plans() {
    git -c core.quotePath=false ls-files .plans \
        | sed -e 's|^\.plans/||' -e '/^archive\//d' -e 's|/.*||' -e 's|\.md$||' \
        | sort -u \
        | awk '{ print; if (sub(/^[0-9]+-/, "")) print }'
}

# Reads changed paths, each ended by a zero byte, and reports the .env files among them.
report_env_files() {
    local path
    local exit_code=0
    while IFS= read -r -d '' path; do
        case "${path##*/}" in
            .env.example) ;;
            .env | .env.*)
                echo "${path}: env-file: remove it from the commit; only .env.example is committed (Dev Bible, Security)"
                exit_code="${EXIT_REFUSED}"
                ;;
        esac
    done
    return "${exit_code}"
}

# Prints the exit code for two checks together: a refusal counts more than a fault, and a fault more than 0.
choose_exit_code() {
    if [ "$1" -eq "${EXIT_REFUSED}" ] || [ "$2" -eq "${EXIT_REFUSED}" ]; then
        echo "${EXIT_REFUSED}"
    elif [ "$1" -ne 0 ]; then
        echo "$1"
    else
        echo "$2"
    fi
}

# Runs the awk program on its input, with the checks that it knows. Each zero byte becomes a byte 1,
# because the awk of macOS stops reading a line at a zero byte. The program knows what a byte 1 stands for.
check_lines() {
    local active_plans=""
    if [ "$1" = "all" ] || [ "$1" = "code" ]; then
        active_plans="$(list_active_plans)" || return
    fi
    LC_ALL=C tr '\000' '\001' \
        | ACTIVE_PLANS="${active_plans}" LC_ALL=C awk -v checks="$1" -v exit_refused="${EXIT_REFUSED}" -f "${ADDED_LINES_PROGRAM}"
}

# Takes "all", "code" or "keys" and a git diff command, and checks what that shows. The .env files
# belong to the keys. Both checks run, so one run names every finding.
check_diff() {
    local checks="$1"
    local env_exit_code=0
    local lines_exit_code=0
    shift
    if [ "${checks}" != "code" ]; then
        print_diff "$@" --name-only --diff-filter=d -z | report_env_files || env_exit_code=$?
    fi
    print_diff "$@" --patch --unified="${CONTEXT_LINES}" | check_lines "${checks}" || lines_exit_code=$?
    return "$(choose_exit_code "${env_exit_code}" "${lines_exit_code}")"
}

# Repeats a merge and prints the tree that git makes by itself. Returns 1 when it stops at a conflict,
# which then stands in that tree. Any other code is a fault. Of a merge of three or more commits it
# repeats only the first two, so what the others bring counts as a change of the merge itself.
repeat_merge() {
    local merge_commit="$1"
    local exit_code=0
    local merge_output
    merge_output="$(git merge-tree --allow-unrelated-histories --name-only --no-messages --write-tree "${merge_commit}^1" "${merge_commit}^2")" || exit_code=$?
    # Below the tree, git lists the files with a conflict.
    echo "${merge_output%%$'\n'*}"
    return "${exit_code}"
}

# Looks for keys and .env files in what one commit adds itself, so in a merge not in what it brings in.
check_commit() {
    local commit="$1"
    local change=(--no-commit-id --root "${commit}")
    local diff_exit_code=0
    local message_exit_code=0
    local repeat_exit_code=0
    local repeated_tree
    if git rev-parse --verify --quiet "${commit}^2" > /dev/null; then
        repeated_tree="$(repeat_merge "${commit}")" || repeat_exit_code=$?
        if [ "${repeat_exit_code}" -gt 1 ]; then
            return "${repeat_exit_code}"
        fi
        change=("${repeated_tree}" "${commit}")
    fi
    check_diff keys diff-tree -r "${change[@]}" || diff_exit_code=$?
    git log --max-count=1 --no-show-signature --format=%B "${commit}" | check_lines message || message_exit_code=$?
    return "$(choose_exit_code "${diff_exit_code}" "${message_exit_code}")"
}

# Takes revisions for git rev-list and looks for keys and .env files in every single commit among
# them, because a push makes each one public, also what a later commit takes out again.
check_each_commit() {
    local commit commits
    local commit_exit_code
    local exit_code=0
    commits="$(git rev-list "$@")" || return
    for commit in ${commits}; do
        commit_exit_code=0
        check_commit "${commit}" | LC_ALL=C sed "s/^/commit ${commit}: /" || commit_exit_code=$?
        exit_code="$(choose_exit_code "${exit_code}" "${commit_exit_code}")"
    done
    if [ "${exit_code}" -eq "${EXIT_REFUSED}" ]; then
        echo "${KEY_ADVICE}"
    fi
    return "${exit_code}"
}

check_staged() {
    local parent
    # The first commit of a repo has no parent, so it is compared with an empty tree.
    parent="$(git rev-parse --verify --quiet HEAD)" || parent="$(git hash-object -t tree /dev/null)"
    check_diff all diff-index --cached "${parent}"
}

check_branch() {
    local base="$1"
    local commits_exit_code=0
    local lines_exit_code=0
    local merge_base
    merge_base="$(git merge-base "${base}" HEAD)" || return
    check_each_commit HEAD --not "${base}" || commits_exit_code=$?
    # A mistake in the code that a later commit repairs is no finding.
    check_diff code diff-tree -r "${merge_base}" HEAD || lines_exit_code=$?
    return "$(choose_exit_code "${commits_exit_code}" "${lines_exit_code}")"
}

mark_checked() {
    local commit mark_path open_changes
    # A submodule that is checked out elsewhere is no change of this repo.
    open_changes="$(git status --porcelain --untracked-files=no --ignore-submodules=all)" || return
    if [ -n "${open_changes}" ]; then
        echo "Not marked: commit your changes first, because the mark is for the newest commit." >&2
        return "${EXIT_REFUSED}"
    fi
    commit="$(git rev-parse HEAD)"
    check_each_commit "${commit}" --not "${PUBLIC_COMMITS}" || return
    mark_path="$(print_mark_path)"
    # The file keeps older marks, so that a second branch needs no new check.
    echo "${commit}" >> "${mark_path}"
    echo "Marked ${commit} as checked."
}

# Prints every marked commit. A mark is the ID of a commit, which stands for its content, its message
# and everything below it.
list_marked_commits() {
    local mark_path
    mark_path="$(print_mark_path)" || return
    if [ -f "${mark_path}" ]; then
        cat "${mark_path}"
    fi
}

# Takes revisions for git rev-list and prints the first merge commit among them that git would not
# make by itself, because somebody settled a conflict or changed something by hand.
find_merge_with_own_changes() {
    local merge_commit merge_commits repeated_tree tree
    local exit_code
    merge_commits="$(git rev-list --merges "$@")" || return
    for merge_commit in ${merge_commits}; do
        exit_code=0
        repeated_tree="$(repeat_merge "${merge_commit}")" || exit_code=$?
        if [ "${exit_code}" -gt 1 ]; then
            return "${exit_code}"
        fi
        tree="$(git rev-parse "${merge_commit}^{tree}")" || return
        if [ "${exit_code}" -eq 1 ] || [ "${repeated_tree}" != "${tree}" ]; then
            echo "${merge_commit}"
            return
        fi
    done
}

# Refuses a pushed branch with a key, or with a commit that no mark covers. A mark covers its
# commit and all below it, also when the push ends below that commit. A merge of two commits that git
# made by itself needs no mark.
check_pushed_ref() {
    local commit="$1"
    local name="$2"
    local marked_commit marked_commits unchecked_commit unchecked_merge
    # Everything after --not is left out, also the marked commits that are added below.
    # A mark can outlive its commit, for example after an amend, when git has cleaned up.
    local revisions=(--ignore-missing "${commit}" --not "${PUBLIC_COMMITS}")
    # The caller handles the exit code, which turns off "set -e" in here.
    # A push can also name a single file, in which nobody looked for a key.
    git rev-parse --verify "${commit}^{commit}" > /dev/null || return
    check_each_commit "${revisions[@]}" || return
    marked_commits="$(list_marked_commits)" || return
    for marked_commit in ${marked_commits}; do
        revisions+=("${marked_commit}")
    done
    unchecked_commit="$(git rev-list --no-merges --max-count=1 "${revisions[@]}")" || return
    if [ -n "${unchecked_commit}" ]; then
        echo "Not pushed: commit ${unchecked_commit} on ${name} is not checked. ${HOW_TO_CHECK}"
        return "${EXIT_REFUSED}"
    fi
    unchecked_merge="$(find_merge_with_own_changes "${revisions[@]}")" || return
    if [ -n "${unchecked_merge}" ]; then
        echo "Not pushed: merge commit ${unchecked_merge} on ${name} is not checked, and it joins three or more commits or holds changes that git did not make by itself, for example after a conflict. ${HOW_TO_CHECK}"
        return "${EXIT_REFUSED}"
    fi
}

# Says whether only the owner and the release workflow change this ref on GitHub.
is_ref_of_owner() {
    case "$1" in
        refs/heads/develop | refs/heads/main | refs/tags/*) return 0 ;;
        *) return 1 ;;
    esac
}

# Reads git's lines "<local ref> <local commit> <remote ref> <remote commit>", one for each pushed ref.
check_pushed() {
    local commit line remote_ref
    local exit_code=0
    local ref_exit_code
    while IFS= read -r line; do
        if ! [[ "${line}" =~ ${PUSHED_REF_PATTERN} ]]; then
            echo "Not pushed: git named a pushed ref in a form that this check does not know: ${line}"
            exit_code="${EXIT_REFUSED}"
            continue
        fi
        commit="${BASH_REMATCH[1]}"
        remote_ref="${BASH_REMATCH[2]}"
        # First, because this counts for a push that deletes the ref too.
        if is_ref_of_owner "${remote_ref}"; then
            echo "Not pushed: ${remote_ref} belongs to the owner. An agent pushes no tag and nothing straight to develop or main; open a pull request instead (Dev Bible, Branches and pull requests)."
            exit_code="${EXIT_REFUSED}"
            continue
        fi
        # A ref that the push deletes has a commit of zeros.
        if [[ "${commit}" =~ ^0+$ ]]; then
            continue
        fi
        ref_exit_code=0
        check_pushed_ref "${commit}" "${remote_ref#refs/heads/}" || ref_exit_code=$?
        exit_code="$(choose_exit_code "${exit_code}" "${ref_exit_code}")"
    done
    return "${exit_code}"
}

print_usage() {
    echo "usage: check-dev-bible.sh --branch <base> | --mark-checked | --pushed | --staged" >&2
}

main() {
    cd "$(git rev-parse --show-toplevel)"
    case "${1:-}" in
        --branch)
            if [ -z "${2:-}" ]; then
                print_usage
                return "${EXIT_USAGE}"
            fi
            check_branch "$2"
            ;;
        --mark-checked) mark_checked ;;
        --pushed) check_pushed ;;
        --staged) check_staged ;;
        *)
            print_usage
            return "${EXIT_USAGE}"
            ;;
    esac
}

main "$@"
