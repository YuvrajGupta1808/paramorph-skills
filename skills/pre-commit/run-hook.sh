# Shared by the two git hooks in hooks/, which source it. The hooks refuse with 1, as git expects.

HOOKS_DIRECTORY="$(cd "$(dirname "$0")" && pwd)"
readonly HOOKS_DIRECTORY
# Repeats EXIT_REFUSED of the check script.
readonly CHECK_REFUSED=3
readonly CHECK_SCRIPT="${HOOKS_DIRECTORY}/../check-dev-bible.sh"
readonly HOOK_REFUSED=1
# The full name, because a local branch or a tag can also be called "origin/develop".
readonly SKILL_ON_DEVELOP="refs/remotes/origin/develop:.claude/skills/pre-commit"

# Git runs these hooks in every repo that a session touches, also in the temporary ones of a test.
# Only a repo that has the skill on its develop is checked.
has_skill() {
    git rev-parse --verify --quiet "${SKILL_ON_DEVELOP}" > /dev/null
}

# Runs the check and ends the hook when it refuses. A check that breaks stops nobody, because CI and
# the reviewer still look at the change.
require_check() {
    local exit_code=0
    if ! has_skill; then
        return
    fi
    bash "${CHECK_SCRIPT}" "$@" >&2 || exit_code=$?
    if [ "${exit_code}" -eq "${CHECK_REFUSED}" ]; then
        exit "${HOOK_REFUSED}"
    fi
    if [ "${exit_code}" -ne 0 ]; then
        echo "WARNING: the Dev Bible check broke (exit ${exit_code}), so git goes on without it." >&2
    fi
}

# Prints the path of the repo's own hook of this name. Our core.hooksPath hides it from git.
print_own_hook() {
    echo "$(git rev-parse --git-common-dir)/hooks/$(basename "$0")"
}

# Says whether the repo has its own hook, and that it is not this file under another path.
has_own_hook() {
    local own_hook="$1"
    [ -x "${own_hook}" ] && [ ! "${own_hook}" -ef "$0" ]
}
