#!/usr/bin/env bash
# Switches the two git hooks of this skill on for one Claude Code session. The SessionStart hook in
# settings.json reads this script from origin/develop and runs it at each start of a session.
#
# It copies the hooks and what they need from origin/develop into the git directory. Git runs that
# copy, so a branch cannot bring hooks of its own, whatever its files in .claude/skills/ say. What its
# .claude/settings.json can still do is in the README of paramorph-skills.
#
# A clone with a single branch knows only origin/main. Where origin/develop does not have the skill,
# this script and the files that it copies come from there.
#
# It exits with 0 when the hooks are on. With any other code it changed nothing in the session.
set -euo pipefail

readonly COPIED_FILES=(check-added-lines.awk check-dev-bible.sh hooks/pre-commit hooks/pre-push run-hook.sh)
readonly COPY_NAME="dev-bible-hooks"
readonly SKILL_PATH=".claude/skills/pre-commit"
# In the order in which they are tried. The full names, because a local branch or a tag can also be
# called "origin/develop".
readonly SOURCE_REVISIONS=(refs/remotes/origin/develop refs/remotes/origin/main)

new_copy=""
trap 'rm -rf "${new_copy}"' EXIT

# Prints the commit from which the skill is taken, and fails when there is none.
find_source_commit() {
    local revision
    for revision in "${SOURCE_REVISIONS[@]}"; do
        if git rev-parse --verify --quiet "${revision}:${SKILL_PATH}" > /dev/null; then
            git rev-parse "${revision}"
            return
        fi
    done
    return 1
}

copy_files() {
    local source_commit="$1"
    local target="$2"
    local file
    for file in "${COPIED_FILES[@]}"; do
        mkdir -p "$(dirname "${target}/${file}")"
        git show "${source_commit}:${SKILL_PATH}/${file}" > "${target}/${file}"
        chmod +x "${target}/${file}"
    done
}

# Moves each new file over the old one, so that another session never finds a hook missing or half
# written. Then it removes what an older copy had and this one does not.
replace_copy() {
    local copy="$1"
    local file path
    mkdir -p "${copy}/hooks"
    for file in "${COPIED_FILES[@]}"; do
        mv -f "${new_copy}/${file}" "${copy}/${file}"
    done
    find "${copy}" ! -type d | while IFS= read -r path; do
        if [[ " ${COPIED_FILES[*]} " != *" ${path#"${copy}/"} "* ]]; then
            rm -f "${path}"
        fi
    done
}

# Prints one line of shell code that sets core.hooksPath for git. It adds that to the settings that
# are there already, because GIT_CONFIG_COUNT counts them all.
print_environment() {
    local hooks_path
    hooks_path="$(printf '%q' "$1")"
    cat << CODE
export "GIT_CONFIG_KEY_\${GIT_CONFIG_COUNT:-0}=core.hooksPath" "GIT_CONFIG_VALUE_\${GIT_CONFIG_COUNT:-0}="${hooks_path} GIT_CONFIG_COUNT="\$((\${GIT_CONFIG_COUNT:-0} + 1))"
CODE
}

# Claude Code runs the file named by CLAUDE_ENV_FILE before each command. A resumed session has the line already.
add_to_session() {
    local line="$1"
    if ! grep -qxF -- "${line}" "${CLAUDE_ENV_FILE}" 2> /dev/null; then
        echo "${line}" >> "${CLAUDE_ENV_FILE}"
    fi
}

# Says whether a folder holds a hook other than the two that ours start. Git's samples end in ".sample".
# husky 9 fills its folder ".husky/_" with a file for each hook of git, and such a file does something only
# when ".husky" has one of the same name.
has_other_hooks() {
    local name path
    for path in "$1"/*; do
        name="${path##*/}"
        if [[ "${name}" == *.sample || "${name}" == pre-commit || "${name}" == pre-push ]]; then
            continue
        fi
        if [[ "$1" == */_ ]] && [ ! -e "${1%/_}/${name}" ]; then
            continue
        fi
        if [ -f "${path}" ] && [ -x "${path}" ]; then
            return 0
        fi
    done
    return 1
}

# Tells the session when git no longer runs some of the repo's own hooks, in .git/hooks or where its own
# core.hooksPath points. The count of 0 leaves out the settings of the session, because ours hides that path.
report_hidden_hooks() {
    local own_hooks_path
    own_hooks_path="$(GIT_CONFIG_COUNT=0 git rev-parse --git-path hooks)"
    if has_other_hooks "${own_hooks_path}"; then
        echo "WARNING: of the git hooks in ${own_hooks_path}, only pre-commit and pre-push run in this session, after the Dev Bible hooks."
    fi
}

main() {
    local copy git_directory source_commit
    # A relative core.hooksPath counts from here.
    cd "$(git rev-parse --show-toplevel)"
    source_commit="$(find_source_commit)"
    git_directory="$(git rev-parse --path-format=absolute --git-common-dir)"
    copy="${git_directory}/${COPY_NAME}"
    new_copy="$(mktemp -d "${copy}.XXXXXX")"
    copy_files "${source_commit}" "${new_copy}"
    replace_copy "${copy}"
    add_to_session "$(print_environment "${copy}/hooks")"
    report_hidden_hooks
}

main
