# Reads a unified diff with lines of context and prints "path:line: rule: what is wrong" for
# each added line that breaks a rule. Exits with exit_refused when it printed anything.
#
# Usage: ACTIVE_PLANS=<one name per line> LC_ALL=C awk -v checks=<checks> -v exit_refused=<code> -f check-added-lines.awk < diff
#
# checks is "all", or "code" for every rule but the one for keys, or "keys" for that one alone. With
# "message" the input is no diff but the message of a commit, and only the rule for keys counts.
#
# It avoids "{36}" in patterns, because older versions of mawk, the awk of Ubuntu, do not know it.

function repeat(pattern, count,    repeated_pattern) {
    while (count-- > 0) {
        repeated_pattern = repeated_pattern pattern
    }
    return repeated_pattern
}

# A comment "check-ignore(<rule>): <reason>" on the line, or alone on the line above, lets a wrong alarm through.
function is_ignored(rule) {
    return index(ignored_rules_here, "(" rule ")") > 0 || index(ignored_rules_above, "(" rule ")") > 0
}

# A key can also stand in a file's name or in the name of a plan, so the whole finding is searched for one.
function report_at(line_number, rule, message,    finding) {
    finding = path ":" line_number ": " rule ": " message
    gsub(secret_pattern, "[not shown]", finding)
    print finding
    has_findings = 1
}

function report(rule, message) {
    if (!is_ignored(rule)) {
        report_at(line, rule, message)
    }
}

# Git quotes a path that holds a quote, a backslash or a control character.
function read_path(header,    text) {
    text = substr(header, length("+++ ") + 1)
    sub(/\t$/, "", text)
    if (text ~ /^"/) {
        text = substr(text, 2, length(text) - 2)
        gsub(/\\"/, "\"", text)
    }
    return substr(text, length("b/") + 1)
}

function classify_path(    file_name) {
    file_name = path
    sub(/.*\//, "", file_name)
    is_code = tolower(file_name) ~ /\.(cjs|cs|cshtml|cts|js|jsx|mjs|mts|razor|ts|tsx)$/
    is_fixture = path ~ /(^|\/)fixtures\//
    is_script = tolower(file_name) ~ /\.(awk|bash|py|sh|tf|tfvars|toml|yaml|yml|zsh)$/ || file_name !~ /\./
    is_sql = tolower(file_name) ~ /\.sql$/
    is_style = tolower(file_name) ~ /\.(css|scss)$/
    is_test = tolower(path) ~ /(^|\/)([^\/]*[._-])?(__tests__|tests?)\// || path ~ /Tests?\// || file_name ~ /\.(spec|test)\.[a-z]+$/ || file_name ~ /Tests?\.cs$/
}

# Gives the rules that a comment on this line lets through, as "(rule)", or an empty text without a reason.
function read_ignored_rules(text,    ignored_rules) {
    if (!match(text, /(\/\/|[\/@]\*|#|--)[ \t]*check-ignore\([a-z-]+\):[ \t]*[A-Za-z0-9]/)) {
        return ""
    }
    ignored_rules = substr(text, RSTART, RLENGTH)
    sub(/^[^(]*/, "", ignored_rules)
    sub(/\).*/, ")", ignored_rules)
    return ignored_rules
}

function check_secrets(text) {
    # No way out here: a key that git has stored counts as leaked.
    if (text ~ secret_pattern || text_with_gaps ~ secret_pattern) {
        report_at(line, "secret", "a key or a token, not shown here; take it out of the commit that adds it (Dev Bible, Security)")
    }
}

function check_todo(text,    pattern, plan) {
    pattern = choose_todo_pattern()
    if (is_fixture || pattern == "" || !match(text, pattern)) {
        return
    }
    plan = substr(text, RSTART + RLENGTH - 1)
    if (plan ~ /^\((#[0-9]+|paramorph-studio\/[a-z0-9-]+)\)/) {
        return
    }
    if (plan !~ /^\([a-z0-9-]+\)/) {
        report("todo", "a TODO needs an issue or a plan, such as TODO(#42) or TODO(proof-match-score) (Dev Bible, Inline documentation)")
        return
    }
    sub(/^\(/, "", plan)
    sub(/\).*/, "", plan)
    if (!(plan in active_plans)) {
        report("todo", "no active plan in .plans/ is named " plan " (Dev Bible, Inline documentation)")
    }
}

# Gives the pattern for a TODO at the start of a comment, or an empty text for a file without code.
# The last character that it matches is the one after TODO.
function choose_todo_pattern() {
    if (is_code || is_style) {
        return "(//+|[/@][*]+|<!--|^[ \t]*[*])[ \t]*TODO([^A-Za-z0-9_]|$)"
    }
    if (is_script) {
        return "(^|[ \t])#+[ \t]*TODO([^A-Za-z0-9_]|$)"
    }
    if (is_sql) {
        return "(--|/[*]+)[ \t]*TODO([^A-Za-z0-9_]|$)"
    }
    return ""
}

# A test may print, but it never needs a breakpoint.
function check_debug_code(text) {
    if (text ~ /(^|[:;{})]|\*\/|else)[ \t]*debugger[ \t]*([;}\/]|$)/ ||
        (!is_test && text ~ /(^|[^A-Za-z0-9_$])(console\.log|Console\.WriteLine)([^A-Za-z0-9_]|$)/)) {
        report("debug-code", "leftover debug output or breakpoint; use the logger or a test (Dev Bible, Debug code)")
    }
}

function check_type_name(text) {
    if (text ~ banned_type_pattern) {
        report("banned-name", "the type's name does not say what it is (Dev Bible, Variables and names)")
    }
}

function check_skipped_test(text) {
    if (!is_test) {
        return
    }
    if (text ~ /(^|[^A-Za-z0-9_.$])(describe|it|suite|test)(\.[a-z]+)*\.(only|skip|skipIf|todo)([^A-Za-z0-9_]|$)/ ||
        text ~ /(^|[^A-Za-z0-9_.$])(fdescribe|fit|xdescribe|xit|xtest)\([ \t]*["'`]/ ||
        text ~ /(^|[^A-Za-z0-9_.$])t\.(skip|todo)\(/ ||
        text ~ /(^|[{,])[ \t]*(only|skip|todo):[ \t]*(true|["'`])/ ||
        text ~ /\[(Fact|Theory)\((.*,)?[ \t]*Skip[ \t]*=/ ||
        text ~ /(^[ \t]*\[[^]]*,[ \t]*|\[)(Explicit|Ignore)[](,]/) {
        report("skipped-test", "a skipped or focused test; every test runs (Dev Bible, Testing)")
    }
}

function report_empty_catch() {
    # The line of the catch may be context, so what its own line lets through was kept from there.
    if (is_catch_changed && index(ignored_rules_for_catch, "(empty-catch)") == 0) {
        report_at(catch_line, "empty-catch", "the error is dropped; handle it or return it (Dev Bible, Structure and conditional flow)")
    }
    is_in_catch = 0
}

function start_catch(is_added) {
    is_in_catch = 1
    is_catch_changed = is_added
    catch_line = line
    ignored_rules_for_catch = ignored_rules_here ignored_rules_above
}

# Follows a catch block over the lines of a hunk. An unchanged line counts too, because taking out
# the body empties a block without adding a line.
function follow_catch(text, is_added,    rest) {
    if (is_in_catch) {
        is_catch_changed = is_catch_changed || is_added
        continue_catch(text)
    }
    # First the catch of a promise with an arrow function, then that with a function, then the block.
    if (!match(text, /\.catch\([ \t]*(async[ \t]*)?(\([^)]*\)([ \t]*:[^=]*)?|[A-Za-z_$][A-Za-z0-9_$]*)[ \t]*=>[ \t]*/) &&
        !match(text, /\.catch\([ \t]*(async[ \t]+)?function[ \t]*([A-Za-z_$][A-Za-z0-9_$]*)?[ \t]*\([^)]*\)([ \t]*:[^{]*)?[ \t]*/) &&
        !match(text, /(^|[^A-Za-z0-9_.$])catch[ \t]*(\([^)]*\))?[ \t]*(when[ \t]*\(.*\))?[ \t]*/)) {
        return
    }
    # A filter of C# can go on over the next lines.
    is_in_filter = substr(text, RSTART) ~ /^[^{]*[^A-Za-z0-9_]when([^A-Za-z0-9_]|$)/
    rest = substr(text, RSTART + RLENGTH)
    if (rest ~ /^\{[ \t]*\}/) {
        start_catch(is_added)
        report_empty_catch()
    } else if (rest ~ /^\{?[ \t]*$/ || rest ~ /^when/) {
        start_catch(is_added)
        has_catch_brace = rest ~ /^\{/
    }
}

# Gives what stands behind the filter "when (...)" of a catch in C#, or an empty text when the filter
# goes on. A line without a filter comes back as it is.
function skip_filter(text) {
    is_in_filter = is_in_filter || text ~ /^[ \t]*when([^A-Za-z0-9_]|$)/
    if (!is_in_filter || text ~ /^[ \t]*\{/) {
        return text
    }
    # A brace inside the filter belongs to a pattern, so only one at the end of the line opens the block.
    if (!match(text, /\)[ \t]*\{[ \t]*\}?[ \t]*$/)) {
        return ""
    }
    return substr(text, RSTART + 1)
}

function continue_catch(text) {
    if (text ~ /^[ \t]*$/) {
        return
    }
    if (!has_catch_brace) {
        text = skip_filter(text)
        if (text == "") {
            return
        }
        has_catch_brace = text ~ /^[ \t]*\{/
        sub(/^[ \t]*\{[ \t]*/, "", text)
        if (text == "") {
            return
        }
    }
    if (has_catch_brace && text ~ /^[ \t]*\}/) {
        report_empty_catch()
        return
    }
    is_in_catch = 0
}

function check_added_line(text) {
    if (checks != "code") {
        check_secrets(text)
    }
    if (checks == "keys") {
        return
    }
    check_todo(text)
    if (is_code && !is_fixture && !is_comment) {
        check_debug_code(text)
        check_skipped_test(text)
        check_type_name(text)
    }
}

# Says whether a line holds a comment and nothing else.
function is_comment_line(text) {
    if (!is_code && !is_style) {
        return text ~ /^[ \t]*(#|--)/
    }
    # In JSX a comment stands in braces.
    if (text ~ /^[ \t]*(\/\/|\{\/\*.*\*\/\}[ \t]*$)/) {
        return 1
    }
    # Razor has comments of its own and those of HTML.
    if (text ~ /^[ \t]*(@\*([^*]|\*[^@])*\*@|<!--([^-]|-[^-])*-->)[ \t]*$/) {
        return 1
    }
    return text ~ /^[ \t]*\/?\*/ && text !~ /\*\/[ \t]*[^ \t]/
}

function read_line(text, is_added) {
    sub(/\r$/, "", text)
    is_comment = is_comment_line(text)
    ignored_rules_here = read_ignored_rules(text)
    if (is_added) {
        check_added_line(text)
    }
    if (is_comment) {
        # A comment in a catch block gives a reason, and whether that one is good is for a reader.
        is_in_catch = 0
    } else if (is_code && !is_fixture && checks != "keys") {
        follow_catch(text, is_added)
    }
    ignored_rules_above = is_comment ? ignored_rules_here : ""
    line++
}

BEGIN {
    plan_count = split(ENVIRON["ACTIVE_PLANS"], plan_names, "\n")
    for (plan_index = 1; plan_index <= plan_count; plan_index++) {
        active_plans[plan_names[plan_index]] = 1
    }

    banned_name_pattern = "(Common|Data|Handler|Helper|Info|Item|Manager|Misc|Object|Processor|Shared|Temp|Util)"
    # After "type" the name needs its "=" or "<", because an import over several lines also has lines
    # that start with "type".
    banned_type_pattern = "^[ \t]*(\\[[^]]*\\][ \t]*)*" \
        "((abstract|const|declare|default|export|file|internal|partial|private|protected|public|readonly|ref|sealed|static|unsafe)[ \t]+)*" \
        "((class|enum|interface|record|record[ \t]+class|record[ \t]+struct|struct)[ \t]+" banned_name_pattern "([^A-Za-z0-9_]|$)" \
        "|delegate[ \t]+[^(]*[ \t]" banned_name_pattern "[ \t]*[(<]" \
        "|type[ \t]+" banned_name_pattern "[ \t]*[=<])"

    # The keys and tokens of Anthropic and GitHub, the key IDs of AWS, the API keys of Google, and a
    # private key. SKILL.md tells Claude to look for every other secret, so it names the same ones.
    # Each pattern takes the rest of a longer key too, because a finding hides only what it matches.
    # A token of a GitHub App (ghs_) can hold dots and underscores, in the form ghs_APPID_JWT that GitHub
    # announced on 2026-04-24. The pattern for it is the one that GitHub recommends.
    secret_pattern = "sk-ant-[a-z]+[0-9]+-" repeat("[A-Za-z0-9_-]", 32) "[A-Za-z0-9_-]*" \
        "|(^|[^A-Za-z0-9])(AKIA|ASIA)" repeat("[A-Z0-9]", 16) "([^A-Za-z0-9]|$)" \
        "|gh[opru]_" repeat("[A-Za-z0-9]", 36) "[A-Za-z0-9]*" \
        "|ghs_" repeat("[A-Za-z0-9._-]", 36) "[A-Za-z0-9._-]*" \
        "|github_pat_" repeat("[A-Za-z0-9_]", 22) "[A-Za-z0-9_]*" \
        "|AIza" repeat("[A-Za-z0-9_-]", 35) "[A-Za-z0-9_-]*" \
        "|-----BEGIN [A-Z ]*PRIVATE KEY"

    if (checks == "message") {
        path = "commit message"
        line = 1
    }
}

# A byte 1 stands for a zero byte. Without them a text in UTF-16 can be read. With a space for each, two
# texts in a binary file stay apart, and the pattern for AWS needs that.
{
    text_with_gaps = $0
    gsub(/\001/, " ", text_with_gaps)
    gsub(/\001/, "")
}

checks == "message" { check_secrets($0); line++; next }

/^diff --git / { header = $0; is_in_hunk = 0; path = ""; next }

# Only a name that this change brings. Taking out a file with a key in its name is fine.
!is_in_hunk && /^(new file mode|rename to) / && checks != "code" && (/^rename/ ? $0 : header) ~ secret_pattern {
    path = "file name"
    report_at(0, "secret", "a key or a token, not shown here; rename the file in the commit that adds it (Dev Bible, Security)")
    path = ""
    next
}

!is_in_hunk && /^\+\+\+ / {
    if ($0 != "+++ /dev/null") {
        path = read_path($0)
        classify_path()
    }
    next
}

/^@@ / {
    split($3, new_lines, ",")
    line = substr(new_lines[1], 2) + 0
    is_in_hunk = 1
    is_in_catch = 0
    ignored_rules_above = ""
    next
}

!is_in_hunk || path == "" { next }

/^-/ { is_catch_changed = 1; next }

/^[ +]/ { read_line(substr($0, 2), /^\+/ ? 1 : 0) }

END { exit has_findings ? exit_refused : 0 }
