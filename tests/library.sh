# Shared by the test files, which source it: assertions, temporary repos and the summary.

readonly INSTALLED_SKILL=".claude/skills/pre-commit"
REPOSITORY_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPOSITORY_DIRECTORY
WORK_DIRECTORY="$(mktemp -d)"
readonly WORK_DIRECTORY
trap 'rm -rf "${WORK_DIRECTORY}"' EXIT

# The tests see no git settings of the person who runs them, and leave none behind.
unset GIT_CONFIG_COUNT GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE
export GIT_AUTHOR_EMAIL="ada@example.invalid" GIT_AUTHOR_NAME="Ada" GIT_COMMITTER_EMAIL="ada@example.invalid" GIT_COMMITTER_NAME="Ada"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_EDITOR=true

failed_count=0
passed_count=0

assert_equals() {
    local name="$1"
    local expected="$2"
    local actual="$3"
    if [ "${expected}" = "${actual}" ]; then
        passed_count=$((passed_count + 1))
        return
    fi
    echo "FAIL ${name}: expected '${expected}', got '${actual}'"
    failed_count=$((failed_count + 1))
}

# Prints a new repo on the branch develop, with one commit and the skill where the sync puts it.
new_repository() {
    local directory
    directory="$(mktemp -d "${WORK_DIRECTORY}/repo.XXXXXX")"
    git -C "${directory}" init --quiet --initial-branch develop
    mkdir -p "${directory}/${INSTALLED_SKILL}"
    cp -R "${REPOSITORY_DIRECTORY}/skills/pre-commit/." "${directory}/${INSTALLED_SKILL}"
    git -C "${directory}" add --all
    git -C "${directory}" commit --quiet --message "first"
    echo "${directory}"
}

# Prints a new repo whose branch develop is on a remote of its own, with feature/x checked out.
new_branch() {
    local repository
    repository="$(new_repository)"
    git init --quiet --bare --initial-branch develop "${repository}.remote"
    git -C "${repository}" remote add origin "${repository}.remote"
    git -C "${repository}" push --quiet --set-upstream origin develop 2> /dev/null
    git -C "${repository}" switch --quiet --create feature/x
    echo "${repository}"
}

# Adds a line to a file and commits it without any hook.
commit_unchecked() {
    local repository="$1"
    local path="$2"
    local line="${3:-run();}"
    echo "${line}" >> "${repository}/${path}"
    git -C "${repository}" add --all
    git -C "${repository}" commit --quiet --message "change ${path}"
}

# Runs the skill's script in a repo.
run_check() {
    local repository="$1"
    shift
    (cd "${repository}" && bash "${INSTALLED_SKILL}/check-dev-bible.sh" "$@")
}

# Adds the repo's own hook of this name. It writes what git gives it to a log and ends with this code.
add_own_hook() {
    local repository="$1"
    local name="$2"
    local exit_code="$3"
    mkdir -p "${repository}/.git/hooks"
    printf '#!/bin/sh\n{ echo "arguments: $*"; cat; } > "%s"\nexit %s\n' "${repository}.log" "${exit_code}" > "${repository}/.git/hooks/${name}"
    chmod +x "${repository}/.git/hooks/${name}"
}

# Runs git with the hooks switched on the way .claude/settings.json does it, for this process only.
git_with_hooks() {
    GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="${INSTALLED_SKILL}/hooks" git "$@"
}

# Runs a command and prints "passes", or "refused" with its exit code.
print_outcome() {
    local exit_code=0
    "$@" > "${WORK_DIRECTORY}/output" 2>&1 || exit_code=$?
    if [ "${exit_code}" -eq 0 ]; then
        echo "passes"
    else
        echo "refused ${exit_code}"
    fi
}

# Runs every function of the test file whose name starts with "test_", and prints the counts last.
run_tests() {
    local test_function
    for test_function in $(declare -F | awk '$3 ~ /^test_/ { print $3 }'); do
        "${test_function}"
    done
    echo "${passed_count} passed, ${failed_count} failed"
    [ "${failed_count}" -eq 0 ]
}
