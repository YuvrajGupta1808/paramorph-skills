# Shared by the test files, which source it: assertions, temporary repos and the summary.

# Repeats EXIT_REFUSED of the check script.
readonly EXIT_REFUSED=3
# Put together here, so that no file of this repo holds a text in the form of a key.
readonly FAKE_LETTERS="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
# shellcheck disable=SC2034
readonly FAKE_TOKEN="gh""p_${FAKE_LETTERS}"
readonly HOOKS_COPY_NAME="dev-bible-hooks"
readonly INSTALLED_SKILL=".claude/skills/pre-commit"
# What git gives the pre-push hook for a ref that does not exist.
# shellcheck disable=SC2034
readonly NO_COMMIT="0000000000000000000000000000000000000000"
REPOSITORY_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPOSITORY_DIRECTORY
# shellcheck disable=SC2034
readonly UNKNOWN_COMMIT="1111111111111111111111111111111111111111"
# Before the three below, because they need it.
WORK_DIRECTORY="$(mktemp -d)"
readonly WORK_DIRECTORY
# The file that Claude Code would give the session of run_git_with_hooks, and the repo in which that starts.
readonly SESSION_ENVIRONMENT="${WORK_DIRECTORY}/session.environment"
readonly SESSION_REPOSITORY="${WORK_DIRECTORY}/session"
# Last, because it needs the line above.
# shellcheck disable=SC2034
readonly SESSION_HOOKS_COPY="${SESSION_REPOSITORY}/.git/${HOOKS_COPY_NAME}"
trap 'rm -rf "${WORK_DIRECTORY}"' EXIT

# The tests see no git settings of the person who runs them, and leave none behind.
unset GIT_CONFIG_COUNT GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE
export GIT_AUTHOR_EMAIL="ada@example.invalid" GIT_AUTHOR_NAME="Ada" GIT_COMMITTER_EMAIL="ada@example.invalid" GIT_COMMITTER_NAME="Ada"
# A fixed clock. The same change on the same commit so has the same ID in every repo and worktree.
export GIT_AUTHOR_DATE="2026-01-01T00:00:00Z" GIT_COMMITTER_DATE="2026-01-01T00:00:00Z"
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
create_repository() {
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
create_branch() {
    local repository
    repository="$(create_repository)"
    git init --quiet --bare --initial-branch develop "${repository}.remote"
    git -C "${repository}" remote add origin "${repository}.remote"
    git -C "${repository}" push --quiet --set-upstream origin develop 2> /dev/null
    git -C "${repository}" switch --quiet --create feature/x
    echo "${repository}"
}

# Prints a clone that knows only the newest commit of main, which has the skill.
create_shallow_clone() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    git -C "${repository}" push --quiet origin develop:main 2> /dev/null
    git clone --quiet --depth 1 --branch main "file://${repository}.remote" "${repository}.clone"
    echo "${repository}.clone"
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

# Deletes a file or a folder and commits that without any hook.
commit_deletion() {
    local repository="$1"
    local path="$2"
    git -C "${repository}" rm -r --quiet "${path}"
    git -C "${repository}" commit --quiet --message "delete ${path}"
}

# Runs a command on develop, pushes what it commits there, and switches back to feature/x.
run_on_develop() {
    local repository="$1"
    shift
    git -C "${repository}" switch --quiet develop
    "$@"
    git -C "${repository}" push --quiet origin develop 2> /dev/null
    git -C "${repository}" switch --quiet feature/x
}

# Prints a new repo like that of create_branch, with a second one as its submodule in the folder child.
create_repository_with_submodule() {
    local child parent
    child="$(create_branch)"
    parent="$(create_branch)"
    git -C "${parent}" -c protocol.file.allow=always submodule --quiet add "${child}.remote" child
    git -C "${parent}" commit --quiet --message "child"
    echo "${parent}"
}

# Prints a repo whose feature/x adds a key in one commit and takes it out in the next one.
create_branch_with_removed_key() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.txt "${FAKE_TOKEN}"
    git -C "${repository}" rm --quiet a.txt
    commit_unchecked "${repository}" b.ts
    echo "${repository}"
}

# Merges these branches into feature/x and adds a line to a file in the merge commit itself.
merge_with_line() {
    local repository="$1"
    local path="$2"
    local line="$3"
    shift 3
    git -C "${repository}" merge --quiet --no-commit --no-ff "$@" > /dev/null 2>&1
    commit_unchecked "${repository}" "${path}" "${line}"
}

# Prints a repo whose feature/x and whose branches feature/one and feature/two each have a commit.
create_three_branches() {
    local name repository
    repository="$(create_branch)"
    for name in one two; do
        git -C "${repository}" switch --quiet --create "feature/${name}" develop
        commit_unchecked "${repository}" "${name}.ts"
    done
    git -C "${repository}" switch --quiet feature/x
    commit_unchecked "${repository}" a.ts
    echo "${repository}"
}

# Adds the worktree <repo>.worktree with the new branch feature/y.
add_worktree() {
    git -C "$1" worktree add --quiet -b feature/y "$1.worktree"
}

# Marks the newest commit of a repo as checked.
mark_checked() {
    run_check "$1" --mark-checked > /dev/null
}

# Runs the skill's script in a repo.
run_check() {
    local repository="$1"
    shift
    (cd "${repository}" && bash "${INSTALLED_SKILL}/check-dev-bible.sh" "$@")
}

# Runs the skill's script in a repo and prints its findings. A check that broke prints that, because it
# would look like one without findings.
print_findings_of() {
    local exit_code=0
    run_check "$@" || exit_code=$?
    if [ "${exit_code}" -ne 0 ] && [ "${exit_code}" -ne "${EXIT_REFUSED}" ]; then
        echo "broke with ${exit_code}"
    fi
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

# Prints a new repo like that of create_branch, whose own hook of this name lies in .husky, as husky sets it up.
create_branch_with_husky_hook() {
    local repository
    repository="$(create_branch)"
    add_own_hook "${repository}" "$1" "$2"
    mv "${repository}/.git/hooks" "${repository}/.husky"
    git -C "${repository}" config core.hooksPath .husky
    echo "${repository}"
}

# Starts a session in a repo: runs the command of settings.json the way Claude Code does.
start_session() {
    local repository="$1"
    local environment_file="$2"
    local command
    command="$(node -p 'require(process.argv[1]).hooks.SessionStart[0].hooks[0].command' "${REPOSITORY_DIRECTORY}/skills/pre-commit/settings.json")"
    CLAUDE_ENV_FILE="${environment_file}" CLAUDE_PROJECT_DIR="${repository}" bash -c "${command}"
}

# Starts the session of run_git_with_hooks once, in a repo of its own.
prepare_session() {
    if [ ! -e "${SESSION_ENVIRONMENT}" ]; then
        mv "$(create_branch)" "${SESSION_REPOSITORY}"
        start_session "${SESSION_REPOSITORY}" "${SESSION_ENVIRONMENT}"
    fi
}

# Prints what a command prints in a session with this environment file.
run_in_session() {
    local environment_file="$1"
    shift
    (
        # shellcheck source=/dev/null
        source "${environment_file}"
        "$@"
    )
}

# Runs git with the hooks on, in a session that started in another repo.
run_git_with_hooks() {
    prepare_session
    run_in_session "${SESSION_ENVIRONMENT}" git "$@"
}

# Takes the name of one file of the skill and a command, and runs that while the hooks lack the file.
run_without_file() {
    local file="$1"
    shift
    prepare_session
    mv "${SESSION_HOOKS_COPY}/${file}" "${WORK_DIRECTORY}/missing"
    "$@"
    mv "${WORK_DIRECTORY}/missing" "${SESSION_HOOKS_COPY}/${file}"
}

# Writes a program "find" that prints this file and then fails, as the real one does at a folder that it cannot read.
create_broken_find() {
    local path="$1"
    local found_file="$2"
    printf '#!/bin/sh\necho "%s"\nexit 1\n' "${found_file}" > "${path}"
    chmod +x "${path}"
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
