#!/usr/bin/env bash
# Checks what a branch adds against the rules of the Dev Bible that a script can judge, and
# remembers which content the skill has checked. Runs with bash 3.2 and with the awk of macOS and Linux.
#
# Usage: check-dev-bible.sh --staged           checks what the next commit adds
#        check-dev-bible.sh --branch [base]    checks what the branch adds since it left base (default origin/develop)
#        check-dev-bible.sh --mark-checked     marks the newest commit as checked
#        check-dev-bible.sh --pushed           reads git's pre-push lines and refuses a commit without a mark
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
readonly MARK_FILE_NAME="dev-bible-checked"
readonly REMOTE_BRANCH_PREFIX="refs/heads/"

# The mark lies in the git directory, so each worktree and submodule has its own and none is committed.
print_mark_path() {
    git rev-parse --git-path "${MARK_FILE_NAME}"
}

# Runs one of git's diff commands so that a person's own diff settings do not change the format.
print_diff() {
    git -c core.quotePath=false "$@" --find-renames --no-color --no-ext-diff --no-textconv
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

    if [ "${env_exit_code}" -eq "${EXIT_REFUSED}" ] || [ "${lines_exit_code}" -eq "${EXIT_REFUSED}" ]; then
        return "${EXIT_REFUSED}"
    fi
    return $((env_exit_code > lines_exit_code ? env_exit_code : lines_exit_code))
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

# Prints the newest commit of the branch itself. A merge brings in only what was checked elsewhere.
print_newest_own_commit() {
    git rev-list --first-parent --no-merges --max-count=1 "$@"
}

mark_checked() {
    local own_commit
    local tree
    # A submodule that is checked out elsewhere is no change of this repo.
    if [ -n "$(git status --porcelain --untracked-files=no --ignore-submodules=all)" ]; then
        echo "Not marked: commit your changes first, because the mark is for the content of the newest commit." >&2
        return "${EXIT_REFUSED}"
    fi
    own_commit="$(print_newest_own_commit HEAD)"
    tree="$(git rev-parse "${own_commit}^{tree}")"
    # The file keeps older marks, so that a second branch needs no new check.
    echo "${tree}" >> "$(print_mark_path)"
    echo "Marked ${own_commit} as checked."
}

# Refuses a pushed branch whose newest own commit is not marked. What a remote already has is not
# pushed again, so a branch that adds nothing of its own passes.
check_pushed_branch() {
    local commit="$1"
    local branch="$2"
    local own_commit tree
    # The caller handles the exit code, which turns off "set -e" in here.
    own_commit="$(print_newest_own_commit "${commit}" --not --remotes)" || return
    if [ -z "${own_commit}" ]; then
        return
    fi
    tree="$(git rev-parse "${own_commit}^{tree}")" || return
    if grep -qxF -- "${tree}" "$(print_mark_path)" 2> /dev/null; then
        return
    fi
    echo "Not pushed: commit ${own_commit} on ${branch} is not checked. Run the skill pre-commit on this branch, then push again."
    return "${EXIT_REFUSED}"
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
