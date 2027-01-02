#!/usr/bin/env bash
# Checks every shell script of this repo with bash and ShellCheck. Run it as: npm run lint
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

# The git hooks have no file ending.
list_shell_scripts() {
    find scripts skills tests -type f \( -name '*.sh' -o -path '*/hooks/*' \) | sort
}

main() {
    local path script_list
    local paths=()
    # In a variable first, because a loop that reads from the command itself hides that "find" failed.
    script_list="$(list_shell_scripts)"
    while IFS= read -r path; do
        bash -n "${path}"
        paths+=("${path}")
    done <<< "${script_list}"

    if command -v shellcheck > /dev/null; then
        shellcheck --shell=bash --external-sources --source-path=SCRIPTDIR "${paths[@]}"
    elif [ -n "${CI:-}" ]; then
        echo "error: ShellCheck is not installed on this runner" >&2
        return 1
    else
        echo "ShellCheck is not installed, so only the syntax was checked. CI runs it."
    fi
    echo "${#paths[@]} shell scripts checked."
}

main "$@"
