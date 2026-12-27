# Shared by check-skills.sh and the tests, which source it.

# Prints the value of one field between the two "---" lines at the top of a SKILL.md.
print_field() {
    local skill_file="$1"
    local field="$2"
    awk -v prefix="${field}: " '
        $0 == "---" { if (++marker_count == 2) exit; next }
        marker_count == 1 && index($0, prefix) == 1 { print substr($0, length(prefix) + 1) }
    ' "${skill_file}"
}
