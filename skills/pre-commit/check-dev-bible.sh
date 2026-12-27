#!/usr/bin/env bash
# Checks what a branch adds against the rules of the Dev Bible that a script can judge, and
# remembers which content the skill has checked. Runs with bash 3.2 and with the awk of macOS and Linux.
#
# Usage: check-dev-bible.sh --branch [base]    checks what the branch adds since it left base (default origin/develop)
#        check-dev-bible.sh --mark-checked     marks the newest commit and all below it as checked
#        check-dev-bible.sh --pushed           reads git's pre-push lines and refuses a commit that no mark covers
#        check-dev-bible.sh --staged           checks what the next commit adds
#
# It exits with 0 when all is well and with 3 when it refuses. Any other code means that it broke.
set -euo pipefail

SKILL_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SKILL_DIRECTORY
readonly ADDED_LINES_PROGRAM="${SKILL_DIRECTORY}/check-added-lines.awk"
readonly DEFAULT_BASE="origin/develop"
# Not 1, the code that bash and git give for faults of their own.
readonly EXIT_REFUSED=3
readonly EXIT_USAGE=2
readonly HOW_TO_CHECK="Run the skill pre-commit on this branch, then push again."
readonly MARK_FILE_NAME="dev-bible-checked"
readonly REMOTE_BRANCH_PREFIX="refs/heads/"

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

# Takes a git diff command and checks what it shows. Both checks run, so one run names every finding.
check_diff() {
    local env_exit_code=0
    local lines_exit_code=0
    local active_plans
    active_plans="$(list_active_plans)"

    print_diff "$@" --name-only --diff-filter=d -z | report_env_files || env_exit_code=$?
    print_diff "$@" --patch --unified=3 \
        | ACTIVE_PLANS="${active_plans}" LC_ALL=C awk -v exit_refused="${EXIT_REFUSED}" -f "${ADDED_LINES_PROGRAM}" \
        || lines_exit_code=$?

    if [ "${env_exit_code}" -ne 0 ]; then
        return "${env_exit_code}"
    fi
    return "${lines_exit_code}"
}

check_staged() {
    local parent
    # The first commit of a repo has no parent, so it is compared with an empty tree.
    parent="$(git rev-parse --verify --quiet HEAD)" || parent="$(git hash-object -t tree /dev/null)"
    check_diff diff-index --cached "${parent}"
}

check_branch() {
    local base="$1"
    local merge_base
    merge_base="$(git merge-base "${base}" HEAD)"
    check_diff diff-tree -r "${merge_base}" HEAD
}

mark_checked() {
    local commit tree
    # A submodule that is checked out elsewhere is no change of this repo.
    if [ -n "$(git status --porcelain --untracked-files=no --ignore-submodules=all)" ]; then
        echo "Not marked: commit your changes first, because the mark is for the content of the newest commit." >&2
        return "${EXIT_REFUSED}"
    fi
    commit="$(git rev-parse HEAD)"
    tree="$(git rev-parse "${commit}^{tree}")"
    # The file keeps older marks, so that a second branch needs no new check.
    echo "${tree}" >> "$(print_mark_path)"
    echo "Marked ${commit} as checked."
}

# Prints the marked commits among those that this commit brings to a remote for the first time.
list_marked_commits() {
    local commits
    local mark_path
    commits="$(git rev-list --format='%T %H' "$1" --not --remotes)" || return
    mark_path="$(print_mark_path)" || return
    if [ -f "${mark_path}" ]; then
        # rev-list also prints lines "commit <id>", which hold no tree and so match no mark.
        awk 'is_mark { marked_trees[$1] = 1; next } $1 in marked_trees { print $2 }' \
            is_mark=1 "${mark_path}" is_mark=0 - <<< "${commits}"
    fi
}

# Takes revisions for git rev-list and prints the first merge commit among them that git would not
# make by itself, because somebody settled a conflict or changed a line by hand. Git repeats each
# merge and shows the difference. For a merge of three or more commits it only prints a warning, so
# such a merge counts too. The options keep a person's settings from adding or hiding something.
find_merge_with_own_changes() {
    local merge_commit merge_commits own_changes
    merge_commits="$(git rev-list --merges "$@")" || return
    for merge_commit in ${merge_commits}; do
        own_changes="$(git show --format= --ignore-submodules=none --no-ext-diff --no-show-signature --no-textconv --remerge-diff "${merge_commit}")" || return
        if [ -n "${own_changes}" ]; then
            echo "${merge_commit}"
            return
        fi
    done
}

# Refuses a pushed branch with a commit that no mark covers. A mark covers its commit and all below it.
# What a remote already has was checked before its own push. A merge that git made by itself needs no mark.
check_pushed_branch() {
    local commit="$1"
    local branch="$2"
    local marked_commit marked_commits unchecked_commit unchecked_merge
    # Everything after --not is left out, also the marked commits that are added below.
    local revisions=("${commit}" --not --remotes)
    # The caller handles the exit code, which turns off "set -e" in here.
    marked_commits="$(list_marked_commits "${commit}")" || return
    for marked_commit in ${marked_commits}; do
        revisions+=("${marked_commit}")
    done
    unchecked_commit="$(git rev-list --no-merges --max-count=1 "${revisions[@]}")" || return
    if [ -n "${unchecked_commit}" ]; then
        echo "Not pushed: commit ${unchecked_commit} on ${branch} is not checked. ${HOW_TO_CHECK}"
        return "${EXIT_REFUSED}"
    fi
    unchecked_merge="$(find_merge_with_own_changes "${revisions[@]}")" || return
    if [ -n "${unchecked_merge}" ]; then
        echo "Not pushed: merge commit ${unchecked_merge} on ${branch} is not checked, and git did not make it by itself, for example because of a conflict. ${HOW_TO_CHECK}"
        return "${EXIT_REFUSED}"
    fi
}

# Reads git's lines "<local ref> <local commit> <remote ref> <remote commit>", one for each pushed ref.
check_pushed() {
    local commit remote_ref
    local branch_exit_code
    local exit_code=0
    while read -r _ commit remote_ref _; do
        # Only a branch gets a pull request. A deleted one has a commit of zeros.
        if [[ "${remote_ref}" != "${REMOTE_BRANCH_PREFIX}"* ]] || [[ "${commit}" =~ ^0+$ ]]; then
            continue
        fi
        branch_exit_code=0
        check_pushed_branch "${commit}" "${remote_ref#"${REMOTE_BRANCH_PREFIX}"}" || branch_exit_code=$?
        # A refusal counts more than a branch at which the check broke.
        if [ "${branch_exit_code}" -ne 0 ] && [ "${exit_code}" -ne "${EXIT_REFUSED}" ]; then
            exit_code="${branch_exit_code}"
        fi
    done
    return "${exit_code}"
}

main() {
    cd "$(git rev-parse --show-toplevel)"
    case "${1:-}" in
        --branch) check_branch "${2:-${DEFAULT_BASE}}" ;;
        --mark-checked) mark_checked ;;
        --pushed) check_pushed ;;
        --staged) check_staged ;;
        *)
            echo "usage: check-dev-bible.sh --branch [base] | --mark-checked | --pushed | --staged" >&2
            return "${EXIT_USAGE}"
            ;;
    esac
}

main "$@"
