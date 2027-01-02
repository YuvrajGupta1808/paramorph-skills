#!/usr/bin/env bash
# Tests the commands of the script that the skill runs by hand.
set -euo pipefail

# shellcheck source=../library.sh
source "$(dirname "${BASH_SOURCE[0]}")/../library.sh"

test_branch() {
    local repository
    repository="$(create_repository)"
    commit_unchecked "${repository}" old.ts "debugger;"
    git -C "${repository}" switch --quiet --create feature/x
    commit_unchecked "${repository}" a.ts "debugger;"
    commit_unchecked "${repository}" b.ts

    assert_equals "the branch check finds what an older commit of the branch added" "a.ts:1" \
        "$(run_check "${repository}" --branch develop | cut -d : -f 1-2)"
    assert_equals "the branch check refuses" "refused ${EXIT_REFUSED}" "$(print_outcome run_check "${repository}" --branch develop)"
}

test_branch_behind_its_base() {
    local repository
    repository="$(create_repository)"
    commit_unchecked "${repository}" old.ts "debugger;"
    git -C "${repository}" switch --quiet --create feature/x
    commit_unchecked "${repository}" a.ts
    git -C "${repository}" switch --quiet develop
    commit_deletion "${repository}" old.ts
    git -C "${repository}" switch --quiet feature/x

    assert_equals "what develop changed since then is not the branch's change" "" "$(print_findings_of "${repository}" --branch develop)"
}

test_branch_without_base() {
    assert_equals "a base that does not exist breaks the check and does not pass" "refused 128" \
        "$(print_outcome run_check "$(create_repository)" --branch refs/remotes/origin/develop)"
    assert_equals "a branch check without a base is a wrong use" "refused 2" "$(print_outcome run_check "$(create_repository)" --branch)"
}

test_line_that_a_later_commit_repairs() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts $'debugger;\ntry { run(); } catch {}'
    git -C "${repository}" rm --quiet a.ts
    commit_unchecked "${repository}" b.ts

    assert_equals "a mistake in the code that a later commit takes out is fine" "" "$(print_findings_of "${repository}" --branch develop)"
}

test_key_that_a_later_commit_removes() {
    local repository
    repository="$(create_branch_with_removed_key)"

    assert_equals "the finding names the commit that added the key" "commit $(git -C "${repository}" rev-parse HEAD~1): a.txt:1: secret" \
        "$(run_check "${repository}" --branch develop | head -n 1 | cut -d : -f 1-4)"
    assert_equals "a key that a later commit removes is refused" "refused ${EXIT_REFUSED}" "$(print_outcome run_check "${repository}" --branch develop)"
    assert_equals "the finding does not print the key" "0" "$(grep -c "${FAKE_LETTERS}" "${WORK_DIRECTORY}/output")"
    assert_equals "the finding says where to read how to get rid of the commit" "1" "$(grep -c '^A key or an .env file stays .* Section 3 of the skill pre-commit says' "${WORK_DIRECTORY}/output")"
    assert_equals "a branch with such a commit gets no mark" "refused ${EXIT_REFUSED}" "$(print_outcome run_check "${repository}" --mark-checked)"
    assert_equals "the mark is not written" "no" "$([ -e "${repository}/.git/dev-bible-checked" ] && echo "yes" || echo "no")"
}

# Puts a clean commit in the place of the newest one, with "git replace", which a push does not follow.
replace_newest_commit_with_clean_one() {
    local clean_commit
    clean_commit="$(git -C "$1" commit-tree -p HEAD~1 -m "clean" "HEAD~1^{tree}")"
    git -C "$1" replace HEAD "${clean_commit}"
}

test_key_behind_a_replacement() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.txt "${FAKE_TOKEN}"
    replace_newest_commit_with_clean_one "${repository}"

    assert_equals "a key in a replaced commit is found" "refused ${EXIT_REFUSED}" "$(print_outcome run_check "${repository}" --branch develop)"
    assert_equals "a replaced commit with a key gets no mark" "refused ${EXIT_REFUSED}" "$(print_outcome run_check "${repository}" --mark-checked)"
}

test_search_behind_a_replacement() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.txt "secret=not-real"
    replace_newest_commit_with_clean_one "${repository}"

    assert_equals "the search of SKILL.md reads the commit that a push sends" "secret=not-real" "$(run_search "${repository}" | grep -oE 'secret=not-real')"
}

test_key_that_stays() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.txt "${FAKE_TOKEN}"
    commit_unchecked "${repository}" b.ts

    assert_equals "a key that stays is one finding" "1" "$(run_check "${repository}" --branch develop | grep -c ': secret: ')"
}

test_new_branch_without_the_key() {
    local repository
    repository="$(create_branch_with_removed_key)"

    # The commands of SKILL.md.
    git -C "${repository}" switch --quiet --create feature/clean
    git -C "${repository}" reset --quiet --soft "$(git -C "${repository}" merge-base refs/remotes/origin/develop HEAD)"
    git -C "${repository}" commit --quiet --message "all in one"
    assert_equals "a new branch without the commit is fine" "passes" "$(print_outcome run_check "${repository}" --branch develop)"
    assert_equals "a new branch without the commit gets a mark" "passes" "$(print_outcome run_check "${repository}" --mark-checked)"
}

# Prints the block of commands in SKILL.md that holds this text.
print_commands_with() {
    awk -v text="$1" '
        $0 == "```bash" { block = ""; is_in_block = 1; next }
        $0 == "```" { if (index(block, text)) { printf "%s", block } is_in_block = 0; next }
        is_in_block { block = block $0 "\n" }
    ' "${REPOSITORY_DIRECTORY}/skills/pre-commit/SKILL.md"
}

run_commands_to_mark() {
    (cd "$1" && TMPDIR="${WORK_DIRECTORY}" bash -c "$(print_commands_with --mark-checked)")
}

test_commands_of_the_skill() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    assert_equals "the commands of SKILL.md end with the line that it names" "Marked $(git -C "${repository}" rev-parse HEAD) as checked." \
        "$(run_commands_to_mark "${repository}" | tail -n 1)"

    commit_unchecked "${repository}" b.ts "debugger;"
    echo "exit 0" > "${repository}/${INSTALLED_SKILL}/check-dev-bible.sh"
    commit_unchecked "${repository}" c.ts
    assert_equals "the commands of SKILL.md do not run the script of the branch" "refused ${EXIT_REFUSED}" "$(print_outcome run_commands_to_mark "${repository}")"

    repository="$(create_branch)"
    commit_deletion "${repository}" .claude
    commit_unchecked "${repository}" a.ts
    assert_equals "the commands of SKILL.md work on a branch without the skill" "passes" "$(print_outcome run_commands_to_mark "${repository}")"
}

test_commands_of_the_skill_leave_no_folder() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    run_commands_to_mark "${repository}" > /dev/null

    assert_equals "the commands of SKILL.md delete their copy of the skill" "0" "$(find "${WORK_DIRECTORY}" -maxdepth 1 -name 'dev-bible-check.*' | grep -c '')"
}

# Runs the last command of the block in SKILL.md that shows the change.
run_search() {
    (cd "$1" && bash -c "$(print_commands_with 'log --patch' | tail -n 1)")
}

test_search_for_other_secrets() {
    local repository
    repository="$(create_branch)"
    iconv -f UTF-8 -t UTF-16LE <<< "password=not-real" > "${repository}/a.txt"
    echo "secret=not-real" > "${repository}/b.txt"
    echo "b.txt -diff" > "${repository}/.gitattributes"
    git -C "${repository}" add --all
    git -C "${repository}" commit --quiet --message "two files that git calls binary"

    assert_equals "the search of SKILL.md reads files that git calls binary" "password=not-real,secret=not-real" \
        "$(run_search "${repository}" | grep -oE '(password|secret)=not-real' | paste -s -d , -)"
    assert_equals "the search names the commit and the file of a hit" "commit $(git -C "${repository}" rev-parse --short HEAD) two files that git calls binary,diff --git a/b.txt b/b.txt,+secret=not-real" \
        "$(run_search "${repository}" | grep -E '^commit |^diff --git a/b.txt|secret=' | paste -s -d , -)"
}

test_search_for_header_that_a_later_commit_removes() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts 'const headers = { Authorization: "not-real" };'
    commit_deletion "${repository}" a.ts
    commit_unchecked "${repository}" a.sh 'send --header "Bearer not-real"'

    assert_equals "the search shows a line with an Authorization header or a bearer token" "3" "$(run_search "${repository}" | grep -c 'not-real')"
}

test_search_in_merge() {
    local repository
    repository="$(create_three_branches)"
    merge_with_line "${repository}" .gitattributes "b.txt -diff" feature/one
    merge_with_line "${repository}" b.txt "secret=not-real" feature/two

    assert_equals "the search reads a file that git calls binary in a merge" "1" "$(run_search "${repository}" | grep -c 'secret=not-real')"
}

test_env_file_that_a_later_commit_removes() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" .env "KEY=1"
    git -C "${repository}" rm --quiet .env
    commit_unchecked "${repository}" b.ts

    assert_equals "an .env file that a later commit removes is refused" "commit $(git -C "${repository}" rev-parse HEAD~1): .env: env-file" \
        "$(run_check "${repository}" --branch develop | head -n 1 | cut -d : -f 1-3)"
}

test_env_file_in_folder() {
    local repository
    repository="$(create_branch)"
    mkdir "${repository}/api"
    commit_unchecked "${repository}" api/.env "KEY=1"

    assert_equals "an .env file in a folder is refused in the check of each commit" "commit $(git -C "${repository}" rev-parse HEAD): api/.env: env-file" \
        "$(run_check "${repository}" --branch develop | head -n 1 | cut -d : -f 1-3)"
}

test_key_in_message() {
    local repository
    repository="$(create_branch)"
    git -C "${repository}" commit --quiet --allow-empty --message "first line" --message "with ${FAKE_TOKEN}"

    assert_equals "a key in the message of a commit is found" "commit $(git -C "${repository}" rev-parse HEAD): commit message:3: secret" \
        "$(run_check "${repository}" --branch develop | head -n 1 | cut -d : -f 1-4)"
}

test_key_in_merge() {
    local repository
    repository="$(create_three_branches)"
    # The attribute hides the diff of the file, as git also does for a file that is no text.
    merge_with_line "${repository}" .gitattributes "*.txt -diff" feature/one
    merge_with_line "${repository}" a.txt "${FAKE_TOKEN}" feature/two
    assert_equals "a key that a merge adds itself is found" "commit $(git -C "${repository}" rev-parse HEAD): a.txt:1: secret" \
        "$(run_check "${repository}" --branch develop | head -n 1 | cut -d : -f 1-4)"

    repository="$(create_three_branches)"
    merge_with_line "${repository}" a.txt "${FAKE_TOKEN}" feature/one feature/two
    assert_equals "a key in a merge of three commits is found" "commit $(git -C "${repository}" rev-parse HEAD): a.txt:1: secret" \
        "$(run_check "${repository}" --branch develop | head -n 1 | cut -d : -f 1-4)"
}

test_key_that_settles_a_conflict() {
    local repository
    repository="$(create_branch)"
    git -C "${repository}" switch --quiet --create feature/other
    commit_unchecked "${repository}" a.txt "other"
    git -C "${repository}" switch --quiet feature/x
    commit_unchecked "${repository}" a.txt "own"
    if git -C "${repository}" merge --quiet feature/other > /dev/null 2>&1; then
        echo "the merge has no conflict" >&2
        return 1
    fi
    echo "both" > "${repository}/a.txt"
    commit_unchecked "${repository}" a.txt "${FAKE_TOKEN}"

    assert_equals "a key that settles a conflict is found" "commit $(git -C "${repository}" rev-parse HEAD): a.txt:2: secret" \
        "$(run_check "${repository}" --branch develop | head -n 1 | cut -d : -f 1-4)"
}

test_key_that_is_public_already() {
    local repository
    repository="$(create_branch)"
    commit_unchecked "${repository}" a.ts
    run_on_develop "${repository}" commit_unchecked "${repository}" a.txt "${FAKE_TOKEN}"
    git -C "${repository}" merge --quiet --no-edit develop

    assert_equals "a key that a merge brings from develop is not the branch's finding" "passes" "$(print_outcome run_check "${repository}" --branch refs/remotes/origin/develop)"
}

test_renamed_file() {
    local repository
    repository="$(create_repository)"
    commit_unchecked "${repository}" old.ts "debugger;"
    git -C "${repository}" mv old.ts new.ts

    assert_equals "the old lines of a renamed file are not added lines" "" "$(print_findings_of "${repository}" --staged)"
}

test_attribute_that_hides_a_diff() {
    local repository
    repository="$(create_repository)"
    echo "*.ts -diff" > "${repository}/.gitattributes"
    echo "debugger;" > "${repository}/a.ts"
    git -C "${repository}" add --all

    assert_equals "a file is read also when .gitattributes hides its diff" "a.ts:1" "$(run_check "${repository}" --staged | cut -d : -f 1-2)"
}

test_file_that_is_only_announced() {
    local repository
    repository="$(create_repository)"
    touch "${repository}/.env"
    git -C "${repository}" add --intent-to-add .env

    assert_equals "a file from add --intent-to-add is not part of the commit" "" "$(print_findings_of "${repository}" --staged)"
}

test_mark_with_open_changes() {
    local repository
    repository="$(create_repository)"
    commit_unchecked "${repository}" a.ts
    echo "stop();" > "${repository}/a.ts"

    assert_equals "a change that is not committed cannot be marked" "refused ${EXIT_REFUSED}" "$(print_outcome run_check "${repository}" --mark-checked)"
}

test_mark_when_git_cannot_read_the_work_tree() {
    local repository
    repository="$(create_repository)"
    echo "*.step filter=missing" > "${repository}/.gitattributes"
    commit_unchecked "${repository}" part.step
    git -C "${repository}" config filter.missing.clean false
    git -C "${repository}" config filter.missing.required true
    # Another time makes git compare the content, for which it needs the filter.
    touch -t 202501010000 "${repository}/part.step"

    assert_equals "a fault of git does not count as a clean work tree" "refused 128" "$(print_outcome run_check "${repository}" --mark-checked)"
}

test_mark_with_untracked_file() {
    local repository
    repository="$(create_repository)"
    touch "${repository}/notes.txt"

    assert_equals "a file outside git does not stop the mark" "passes" "$(print_outcome run_check "${repository}" --mark-checked)"
}

test_mark_with_submodule_at_another_commit() {
    local repository
    repository="$(create_repository_with_submodule)"
    commit_unchecked "${repository}/child" a.ts

    assert_equals "a submodule at another commit does not stop the mark" "passes" "$(print_outcome run_check "${repository}" --mark-checked)"
}

test_key_in_commit_without_parent() {
    local repository
    repository="$(create_branch)"
    cp -R "${repository}/.claude" "${repository}.claude"
    git -C "${repository}" switch --quiet --orphan feature/orphan
    mv "${repository}.claude" "${repository}/.claude"
    commit_unchecked "${repository}" a.txt "${FAKE_TOKEN}"

    assert_equals "a key in a commit without a parent is refused" "refused ${EXIT_REFUSED}" "$(print_outcome run_check "${repository}" --mark-checked)"
}

test_mark_is_not_committed() {
    local repository
    repository="$(create_repository)"
    run_check "${repository}" --mark-checked > /dev/null

    assert_equals "the mark is no file of the repo" "" "$(git -C "${repository}" status --porcelain)"
}

test_first_commit() {
    local repository
    repository="$(mktemp -d "${WORK_DIRECTORY}/empty.XXXXXX")"
    git -C "${repository}" init --quiet
    echo "debugger;" > "${repository}/a.ts"
    git -C "${repository}" add --all

    assert_equals "the first commit of a repo is checked" "a.ts:1" \
        "$(cd "${repository}" && bash "${REPOSITORY_DIRECTORY}/skills/pre-commit/check-dev-bible.sh" --staged | cut -d : -f 1-2)"
}

test_start_from_folder() {
    local repository
    repository="$(create_repository)"
    mkdir -p "${repository}/.plans" "${repository}/src"
    touch "${repository}/.plans/upload-limit.md"
    echo "// TODO(upload-limit): later" > "${repository}/src/a.ts"
    git -C "${repository}" add --all

    assert_equals "the check finds the plans from a folder of the repo" "passes" \
        "$(cd "${repository}/src" && print_outcome bash "../${INSTALLED_SKILL}/check-dev-bible.sh" --staged)"
}

test_env_file_beside_a_fault() {
    local repository
    repository="$(create_repository)"
    touch "${repository}/.env"
    git -C "${repository}" add .env
    rm "${repository:?}/${INSTALLED_SKILL:?}/check-added-lines.awk"

    assert_equals "an .env file is refused also when the other check breaks" "refused ${EXIT_REFUSED}" "$(print_outcome run_check "${repository}" --staged)"
}

# Gives the script git's pre-push lines for these commits, and prints the outcome.
print_pushed_outcome() {
    local repository="$1"
    local commit
    shift
    for commit in "$@"; do
        echo "refs/heads/x ${commit} refs/heads/x ${NO_COMMIT}"
    done > "${WORK_DIRECTORY}/refs"
    print_outcome run_check "${repository}" --pushed < "${WORK_DIRECTORY}/refs"
}

test_pushed_commit_that_git_does_not_know() {
    local repository
    repository="$(create_repository)"

    assert_equals "a commit that git does not know breaks the check and does not pass" "refused 128" "$(print_pushed_outcome "${repository}" "${UNKNOWN_COMMIT}")"
    assert_equals "a refusal counts more than a later fault" "refused ${EXIT_REFUSED}" "$(print_pushed_outcome "${repository}" "$(git -C "${repository}" rev-parse HEAD)" "${UNKNOWN_COMMIT}")"
    assert_equals "a refusal counts more than an earlier fault" "refused ${EXIT_REFUSED}" "$(print_pushed_outcome "${repository}" "${UNKNOWN_COMMIT}" "$(git -C "${repository}" rev-parse HEAD)")"
}

test_unknown_command() {
    assert_equals "an unknown command is no refusal" "refused 2" "$(print_outcome run_check "$(create_repository)" --unknown)"
}

run_tests
