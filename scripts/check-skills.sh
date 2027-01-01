#!/usr/bin/env bash
# Checks that each skill can be copied into another repo and loaded there. Run it as: npm run build
#
# Usage: check-skills.sh [folder with the skills]
set -euo pipefail

# The limit that the Agent Skills format sets for a description.
readonly DESCRIPTION_MAX_CHARACTERS=1024
REPOSITORY_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPOSITORY_DIRECTORY
readonly SKILLS_DIRECTORY="${1:-${REPOSITORY_DIRECTORY}/skills}"

failure_count=0

report() {
    echo "FAIL $1: $2" >&2
    failure_count=$((failure_count + 1))
}

# Prints the value of one field between the two "---" lines at the top of a SKILL.md.
print_field() {
    local skill_file="$1"
    local field="$2"
    awk -v prefix="${field}: " '
        $0 == "---" { if (++marker_count == 2) exit; next }
        marker_count == 1 && index($0, prefix) == 1 { print substr($0, length(prefix) + 1) }
    ' "${skill_file}"
}

# Says whether the value of a field goes on below its own line, as YAML allows: after ">" or "|", or
# on lines that are indented.
has_several_lines() {
    local skill_file="$1"
    local field="$2"
    awk -v prefix="${field}: " '
        $0 == "---" { if (++marker_count == 2) exit; next }
        marker_count != 1 { next }
        /^[^ \t]/ { is_in_field = index($0, prefix) == 1 }
        is_in_field && (/^[ \t]+[^ \t]/ || /^[^:]*:[ \t]+[>|]/) { is_found = 1; exit }
        END { exit !is_found }
    ' "${skill_file}"
}

# Says whether a description without quotes holds what YAML does not read as text: a colon or a comment.
is_broken_yaml_text() {
    [[ "$1" != [\"\']* && ("$1" == *": "* || "$1" == *: || "$1" == *" #"*) ]]
}

# Says whether a field stands between the "---" lines, also with its value on the lines below it.
has_field() {
    local skill_file="$1"
    local field="$2"
    awk -v pattern="^[ \t]*[\"']?${field}[\"']?[ \t]*:" '
        $0 == "---" { if (++marker_count == 2) exit; next }
        marker_count == 1 && $0 ~ pattern { is_found = 1; exit }
        END { exit !is_found }
    ' "${skill_file}"
}

check_skill() {
    local directory="$1"
    local name="${directory##*/}"
    local skill_file="${directory}/SKILL.md"
    local description
    local hook
    if [ ! -f "${skill_file}" ]; then
        report "${name}" "SKILL.md is missing"
        return
    fi
    if [ "$(print_field "${skill_file}" name)" != "${name}" ]; then
        report "${name}" "the name in SKILL.md is not the name of the folder"
    fi
    description="$(print_field "${skill_file}" description)"
    if [ -z "${description}" ] || [ "${#description}" -gt "${DESCRIPTION_MAX_CHARACTERS}" ] || has_several_lines "${skill_file}" description; then
        report "${name}" "the description needs 1 to ${DESCRIPTION_MAX_CHARACTERS} characters on one line"
    fi
    if is_broken_yaml_text "${description}"; then
        report "${name}" "the description needs quotes, because it holds ': ' or ' #' or ends with ':'"
    fi
    if has_field "${skill_file}" allowed-tools; then
        report "${name}" "a skill in a public repo grants itself no tools"
    fi
    for hook in "${directory}"/hooks/*; do
        if [ -f "${hook}" ] && [ ! -x "${hook}" ]; then
            report "${name}" "git cannot run hooks/${hook##*/}: it is not executable"
        fi
    done
}

main() {
    local directory
    local skill_count=0
    for directory in "${SKILLS_DIRECTORY}"/*; do
        [ -d "${directory}" ] || continue
        check_skill "${directory}"
        skill_count=$((skill_count + 1))
    done
    if [ "${skill_count}" -eq 0 ]; then
        report "skills" "no skill found in ${SKILLS_DIRECTORY}"
    fi
    if [ "${failure_count}" -gt 0 ]; then
        return 1
    fi
    echo "${skill_count} skill(s) ready to copy."
}

main
