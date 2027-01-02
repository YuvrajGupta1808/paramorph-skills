# Shared by the two git hooks in hooks/, which source it. The hooks refuse with 1, as git expects.

# First, because CHECK_SCRIPT needs it.
HOOKS_DIRECTORY="$(cd "$(dirname "$0")" && pwd)"
readonly HOOKS_DIRECTORY
# Repeats EXIT_REFUSED of the check script.
readonly CHECK_REFUSED=3
readonly CHECK_SCRIPT="${HOOKS_DIRECTORY}/../check-dev-bible.sh"
readonly HOOK_REFUSED=1
readonly SKILL_PATH=".claude/skills/pre-commit"

# Git runs these hooks in every repo that a session touches, also in the temporary ones of a test.
# Only a repo that has the skill on its develop or main is checked. A clone with a single branch knows
# only main. The full names, because a local branch or a tag can also be called "origin/develop".
has_skill() {
    git rev-parse --verify --quiet "refs/remotes/origin/develop:${SKILL_PATH}" > /dev/null ||
        git rev-parse --verify --quiet "refs/remotes/origin/main:${SKILL_PATH}" > /dev/null
}

# Runs the check and ends the hook when it refuses. When the check breaks, it returns that exit code,
# and each hook decides what follows.
require_check() {
    local exit_code=0
    if ! has_skill; then
        return
    fi
    bash "${CHECK_SCRIPT}" "$@" >&2 || exit_code=$?
    if [ "${exit_code}" -eq "${CHECK_REFUSED}" ]; then
        exit "${HOOK_REFUSED}"
    fi
    return "${exit_code}"
}

# Prints the path of the repo's own hook of this name, in .git/hooks or where its own core.hooksPath
# points. The count of 0 leaves out the settings of the session, because ours hides that path.
print_own_hook() {
    GIT_CONFIG_COUNT=0 git rev-parse --git-path "hooks/$(basename "$0")"
}

# Says whether the repo has its own hook, and that it is not this file under another path.
has_own_hook() {
    local own_hook="$1"
    [ -x "${own_hook}" ] && [ ! "${own_hook}" -ef "$0" ]
}
