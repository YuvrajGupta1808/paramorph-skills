#!/usr/bin/env bash
# Tests what the script finds in the lines that a commit adds.
set -euo pipefail

# shellcheck source=../library.sh
source "$(dirname "${BASH_SOURCE[0]}")/../library.sh"

readonly FAKE_CAPITALS="AAAAAAAAAAAAAAAA"

REPOSITORY="$(create_repository)"
readonly REPOSITORY
mkdir -p "${REPOSITORY}/.plans/archive/0003-old-plan" "${REPOSITORY}/.plans/0012-proof-score"
touch "${REPOSITORY}/.plans/archive/0003-old-plan/README.md" "${REPOSITORY}/.plans/0012-proof-score/README.md" "${REPOSITORY}/.plans/upload-limit.md"
git -C "${REPOSITORY}" add --all
git -C "${REPOSITORY}" commit --quiet --message "plans"
START_COMMIT="$(git -C "${REPOSITORY}" rev-parse HEAD)"
readonly START_COMMIT

# Runs the script on every open change, and puts the repo back as it was at the start.
print_findings() {
    git -C "${REPOSITORY}" add --all --force
    print_findings_of "${REPOSITORY}" --staged
    git -C "${REPOSITORY}" reset --quiet --hard "${START_COMMIT}"
}

# Prints "line rule" for each finding in a new file with this content, joined by commas.
print_rules() {
    local path="$1"
    local content="$2"
    mkdir -p "$(dirname "${REPOSITORY}/${path}")"
    printf '%b' "${content}" > "${REPOSITORY}/${path}"
    print_findings | sed -E 's/^.*:([0-9]+): ([a-z-]+): .*/\1 \2/' | paste -s -d , -
}

# Prints the rule and how many of these lines break it, each in the same new file.
count_findings() {
    local path="$1"
    shift
    mkdir -p "$(dirname "${REPOSITORY}/${path}")"
    printf '%s\n' "$@" > "${REPOSITORY}/${path}"
    print_findings | sed -E 's/^.*:[0-9]+: ([a-z-]+): .*/\1/' | sort | uniq -c | awk '{ print $1, $2 }' | paste -s -d , -
}

# Prints the file endings, of those given, at which this line is a finding.
print_endings_with_finding() {
    local line="$1"
    local ending
    shift
    for ending in "$@"; do
        echo "${line}" > "${REPOSITORY}/a.${ending}"
    done
    print_findings | sed -E 's/^a\.([a-z]+):.*/\1/' | paste -s -d ' ' -
}

test_check_that_breaks() {
    rm "${REPOSITORY:?}/${INSTALLED_SKILL:?}/check-added-lines.awk"

    assert_equals "a check that breaks does not look like one without findings" "broke with 2" "$(print_findings 2> /dev/null)"
}

test_file_endings() {
    local code_endings=(cjs cs cshtml cts js jsx mjs mts razor ts tsx)
    local script_endings=(awk bash py sh tf tfvars toml yaml yml zsh)
    assert_equals "every kind of code is read" "${code_endings[*]}" "$(print_endings_with_finding '{ debugger; }' "${code_endings[@]}" md)"
    assert_equals "every kind of script is read" "${script_endings[*]}" "$(print_endings_with_finding '# TODO later' "${script_endings[@]}" md)"
    assert_equals "every kind of style is read" "css scss" "$(print_endings_with_finding '/* TODO later */' css md scss)"
}

test_debug_code() {
    assert_equals "console.log is found" "1 debug-code" "$(print_rules src/a.ts 'console.log("x");\n')"
    assert_equals "Console.WriteLine is found" "1 debug-code" "$(print_rules src/A.cs '    System.Console.WriteLine("x");\n')"
    assert_equals "debugger is found" "1 debug-code" "$(print_rules src/a.ts 'if (isOpen) debugger;\n')"
    assert_equals "debugger in a file with its ending in capitals is found" "1 debug-code" "$(print_rules src/A.TS 'debugger;\n')"
    assert_equals "debugger without a semicolon is found" "1 debug-code" "$(print_rules src/a.js 'debugger\n')"
    assert_equals "debugger before a closing brace is found" "1 debug-code" "$(print_rules src/a.ts 'if (isOpen) { debugger }\n')"
    assert_equals "debugger after another statement is found" "1 debug-code" "$(print_rules src/a.ts 'run(); debugger;\n')"
    assert_equals "debugger after a colon is found" "1 debug-code" "$(print_rules src/a.ts 'case 1: debugger;\n')"
    assert_equals "debugger after else is found" "1 debug-code" "$(print_rules src/a.ts 'else debugger;\n')"
    assert_equals "debugger before a comment is found" "1 debug-code" "$(print_rules src/a.ts 'debugger // look here\n')"
    assert_equals "code after a comment on the same line is read" "1 debug-code,3 debug-code" "$(print_rules src/a.ts '/* one */ console.log("x");\n/* two\n*/ debugger;\n')"
    assert_equals "a line of a file from Windows is read" "1 debug-code" "$(print_rules src/a.ts 'debugger\r\n')"
    assert_equals "debugger in a test is found" "1 debug-code" "$(print_rules tests/a.test.ts 'debugger;\n')"
    assert_equals "debug code in a folder fixture is found" "1 debug-code" "$(print_rules src/fixture/a.ts 'debugger;\n')"
    assert_equals "debug code in a fixture is fine" "" "$(print_rules tests/fixtures/a.ts 'console.log("x");\ndebugger;\n')"
    assert_equals "console.log in a test is fine" "" "$(print_rules tests/a.test.ts 'console.log("x");\n')"
    assert_equals "Console.WriteLine in a C# test project is fine" "" "$(print_rules Core.Tests/A.cs 'Console.WriteLine("x");\n')"
    assert_equals "Console.WriteLine in a folder of unit tests is fine" "" "$(print_rules Core.UnitTests/A.cs 'Console.WriteLine("x");\n')"
    assert_equals "console.log in a folder unit-tests is fine" "" "$(print_rules unit-tests/a.ts 'console.log("x");\n')"
    assert_equals "console.log in a folder __tests__ is fine" "" "$(print_rules src/__tests__/a.ts 'console.log("x");\n')"
    assert_equals "console.log in a folder test is fine" "" "$(print_rules test/a.ts 'console.log("x");\n')"
    assert_equals "console.log in a file with the ending of a test is fine" "" "$(print_rules src/a.test.ts 'console.log("x");\n')"
    assert_equals "Console.WriteLine in a C# file named for one test is fine" "" "$(print_rules src/UploadTest.cs 'Console.WriteLine("x");\n')"
    assert_equals "a folder that only ends in the same letters holds no tests" "1 debug-code" "$(print_rules contest/a.ts 'console.log("x");\n')"
    assert_equals "Console.WriteLine in a C# test file is fine" "" "$(print_rules src/UploadTests.cs 'Console.WriteLine("x");\n')"
    assert_equals "a longer name is fine" "" "$(print_rules src/a.ts 'myconsole.log("x");\nconsole.logger();\n')"
    assert_equals "the word debugger in a text is fine" "" "$(print_rules src/a.ts 'const hint = "Use a debugger;";\n// a debugger;\n')"
    assert_equals "a document may name console.log" "" "$(print_rules docs/a.md 'console.log("x")\n')"
}

test_todo() {
    assert_equals "a TODO without a name is found" "1 todo" "$(print_rules src/a.ts '// TODO: later\n')"
    assert_equals "a TODO at the end of a line is found" "1 todo" "$(print_rules src/a.ts 'call(); // TODO\n')"
    assert_equals "a TODO in a block comment is found" "1 todo,3 todo" "$(print_rules src/a.ts '/* TODO later */\n/**\n * TODO later\n */\n')"
    assert_equals "a TODO in a comment of Razor or HTML is found" "1 todo,2 todo" "$(print_rules Pages/a.razor '@* TODO later *@\n<!-- TODO later -->\n')"
    assert_equals "a TODO with a name that no plan can have is found" "1 todo" "$(print_rules src/a.ts '// TODO(Ada): later\n')"
    assert_equals "a TODO in a shell script is found" "1 todo" "$(print_rules scripts/a.sh '# TODO later\n')"
    assert_equals "a TODO in a file without an ending is found" "1 todo" "$(print_rules Dockerfile '# TODO later\n')"
    assert_equals "a TODO in SQL is found" "1 todo" "$(print_rules migrations/1.sql '-- TODO later\n')"
    assert_equals "a TODO in a block comment of SQL is found" "1 todo" "$(print_rules migrations/1.sql '/* TODO later */\n')"
    assert_equals "a TODO with an issue is fine" "" "$(print_rules src/a.ts '// TODO(#42): later\n')"
    assert_equals "a TODO with an active plan is fine" "" "$(print_rules src/a.ts '// TODO(upload-limit): later\n')"
    assert_equals "a TODO with a plan's number and name is fine" "" "$(print_rules src/a.ts '// TODO(0012-proof-score): later\n')"
    assert_equals "a TODO with a plan's name alone is fine" "" "$(print_rules src/a.ts '// TODO(proof-score): later\n')"
    assert_equals "a TODO with a plan in paramorph-studio is fine" "" "$(print_rules src/a.ts '// TODO(paramorph-studio/any-plan): later\n')"
    assert_equals "a TODO with an archived plan is found" "1 todo" "$(print_rules src/a.ts '// TODO(old-plan): later\n')"
    assert_equals "the archive is no plan" "1 todo" "$(print_rules src/a.ts '// TODO(archive): later\n')"
    assert_equals "a TODO inside a sentence is fine" "" "$(print_rules src/a.ts '// Reads each TODO of a file.\n// TODOS\n')"
    assert_equals "a TODO in a fixture is fine" "" "$(print_rules tests/fixtures/a.ts '// TODO: later\n')"
}

test_empty_catch() {
    assert_equals "an empty catch on one line is found" "1 empty-catch" "$(print_rules src/a.ts 'try { run(); } catch (error) {}\n')"
    assert_equals "an empty catch without a variable is found" "1 empty-catch" "$(print_rules src/a.ts '} catch { }\n')"
    assert_equals "an empty catch over two lines is found" "2 empty-catch" "$(print_rules src/a.ts 'try { run();\n} catch (error) {\n}\n')"
    assert_equals "an empty catch in C# over three lines is found" "1 empty-catch" "$(print_rules src/A.cs 'catch (Exception)\n{\n}\n')"
    assert_equals "an empty catch with a filter is found" "1 empty-catch" "$(print_rules src/A.cs 'catch (Exception e) when (IsLate(e))\n{ }\n')"
    assert_equals "an empty catch with a filter on a line of its own is found" "1 empty-catch" "$(print_rules src/A.cs 'catch (Exception e)\n    when (IsLate(e))\n{\n}\n')"
    assert_equals "an empty catch with a filter over several lines is found" "1 empty-catch,6 empty-catch" \
        "$(print_rules src/A.cs 'catch (Exception e)\n    when (IsLate(e)\n        && e is { HResult: 5 })\n{\n}\ncatch (Exception e) when (IsLate(e)\n    || IsOld(e)) { }\n')"
    assert_equals "a catch with a filter on a line of its own and a body is fine" "" "$(print_rules src/A.cs 'catch (Exception e)\n    when (IsLate(e))\n{\n    throw;\n}\n')"
    assert_equals "an empty catch of a promise is found" "1 empty-catch" "$(print_rules src/a.ts 'await run().catch(() => {});\n')"
    assert_equals "an empty catch of a promise without brackets is found" "1 empty-catch" "$(print_rules src/a.ts 'run().catch(error => {});\n')"
    assert_equals "an empty async catch of a promise is found" "1 empty-catch" "$(print_rules src/a.ts 'run().catch(async () => {});\n')"
    assert_equals "an empty catch of a promise over two lines is found" "1 empty-catch" "$(print_rules src/a.ts 'run().catch(() => {\n});\n')"
    assert_equals "an empty catch of a promise with types is found" "1 empty-catch" "$(print_rules src/a.ts 'run().catch((error: unknown): void => {});\n')"
    assert_equals "an empty catch of a promise with a function is found" "1 empty-catch" "$(print_rules src/a.ts 'run().catch(function () {});\n')"
    assert_equals "an empty catch of a promise with a named async function is found" "1 empty-catch" "$(print_rules src/a.ts 'run().catch(async function ignore(error) {\n});\n')"
    assert_equals "a catch of a promise with a function that has a body is fine" "" "$(print_rules src/a.ts 'run().catch(function (error) {\n    report(error);\n});\n')"
    assert_equals "a catch of a promise with a body is fine" "" "$(print_rules src/a.ts 'run().catch((error) => {\n    report(error);\n});\n')"
    assert_equals "a function after the catch of a promise may be empty" "" "$(print_rules src/a.ts 'run().catch(report).then(() => {});\n')"
    assert_equals "an empty catch with a space after its brace is found" "1 empty-catch" "$(print_rules src/a.ts '} catch { \n}\n')"
    assert_equals "an empty catch in a test is found" "1 empty-catch" "$(print_rules tests/a.test.ts 'try { run(); } catch {}\n')"
    assert_equals "an empty catch in a fixture is fine" "" "$(print_rules tests/fixtures/a.ts 'try { run(); } catch {}\n')"
    assert_equals "a catch with a body is fine" "" "$(print_rules src/a.ts '} catch (error) {\n    report(error);\n}\n')"
    assert_equals "a C# catch with a body is fine" "" "$(print_rules src/A.cs 'catch (Exception)\n{\n    throw;\n}\n')"
    assert_equals "a catch with a reason in it is left to the reader" "" "$(print_rules src/a.ts '} catch {\n    // The file is gone already.\n}\n')"
}

# Commits a file with the first content, changes it to the second, and prints the findings in that change.
print_findings_after_change() {
    local path="$1"
    local old_content="$2"
    local new_content="$3"
    mkdir -p "$(dirname "${REPOSITORY}/${path}")"
    printf '%b' "${old_content}" > "${REPOSITORY}/${path}"
    git -C "${REPOSITORY}" add --all
    git -C "${REPOSITORY}" commit --quiet --message "the first content of ${path}"
    printf '%b' "${new_content}" > "${REPOSITORY}/${path}"
    print_findings | cut -d : -f 1-3
}

test_catch_that_loses_its_body() {
    assert_equals "a catch that loses its body is found" "src/a.ts:2: empty-catch" \
        "$(print_findings_after_change src/a.ts 'try {\n} catch (error) {\n    report(error);\n}\n' 'try {\n} catch (error) {\n}\n')"
    assert_equals "a catch with its filter and its brace on lines of their own that loses its body is found" "src/A.cs:4: empty-catch" \
        "$(print_findings_after_change src/A.cs 'try\n{\n}\ncatch (IOException e)\n    when (IsLate(e))\n{\n    Report();\n}\n' 'try\n{\n}\ncatch (IOException e)\n    when (IsLate(e))\n{\n}\n')"
}

test_old_empty_catch() {
    assert_equals "an old empty catch beside a new line is no finding" "" \
        "$(print_findings_after_change src/a.ts 'try {\n} catch {\n}\n' 'try {\n} catch {\n}\nrun();\n')"
}

test_type_name() {
    assert_equals "a banned class name is found" "1 banned-name" "$(print_rules src/a.ts 'export class Manager {}\n')"
    assert_equals "a banned type name is found" "1 banned-name" "$(print_rules src/a.ts 'type Data = string;\n')"
    assert_equals "a banned type name with a parameter is found" "1 banned-name" "$(print_rules src/a.ts 'export type Item<Part> = Part[];\n')"
    assert_equals "a banned C# delegate name is found" "1 banned-name,2 banned-name" \
        "$(print_rules src/A.cs 'public delegate void Handler(object sender);\ndelegate Dictionary<string, int> Item<T>(T part);\n')"
    assert_equals "a delegate with a parameter of such a type is fine" "" "$(print_rules src/A.cs 'public delegate void PartChanged(object sender, Item<int> part);\n')"
    assert_equals "a type that is only imported is fine" "" "$(print_rules src/a.ts 'import {\n    type Handler,\n    type Item\n} from "library";\n')"
    assert_equals "a banned C# record name is found" "1 banned-name" "$(print_rules src/A.cs 'public sealed record struct Item(int Id);\n')"
    assert_equals "a banned C# class name after an attribute is found" "1 banned-name" "$(print_rules src/A.cs '[Serializable] public class Data\n')"
    assert_equals "every banned name is found" "13 banned-name" \
        "$(count_findings src/a.ts "class "{Common,Data,Handler,Helper,Info,Item,Manager,Misc,Object,Processor,Shared,Temp,Util})"
    assert_equals "every kind of type is found" "7 banned-name" \
        "$(count_findings src/A.cs {class,enum,interface,record,"record class","record struct",struct}" Data")"
    assert_equals "a type is found after every modifier" "16 banned-name" \
        "$(count_findings src/A.cs {abstract,const,declare,default,export,file,internal,partial,private,protected,public,readonly,ref,sealed,static,unsafe}" class Data")"
    assert_equals "a banned interface name is found in a test" "1 banned-name" "$(print_rules tests/a.test.ts 'interface Info {\n')"
    assert_equals "a banned name in a fixture is fine" "" "$(print_rules tests/fixtures/a.ts 'class Manager {}\n')"
    assert_equals "a name that only ends in a banned word is fine" "" "$(print_rules src/a.ts 'class ViewManager {}\ninterface ItemList {}\n')"
    assert_equals "a sentence about a type is fine" "" "$(print_rules src/a.ts '// The type Data is gone.\nconst hint = "class Data";\n')"
}

test_skipped_test() {
    assert_equals "a focused test is found" "1 skipped-test" "$(print_rules tests/a.test.ts 'it.only("adds", () => {});\n')"
    assert_equals "a skipped group is found" "1 skipped-test" "$(print_rules src/a.spec.ts 'describe.skip("adds", () => {});\n')"
    assert_equals "a test skipped by an option is found" "1 skipped-test" "$(print_rules tests/a.test.ts 'test("adds", { skip: true }, () => {});\n')"
    assert_equals "a test skipped by an option on a line of its own is found" "2 skipped-test" "$(print_rules tests/a.test.ts 'test("adds", {\n    skip: true,\n}, () => {});\n')"
    assert_equals "a test that skips itself is found" "1 skipped-test" "$(print_rules tests/a.test.ts '    t.skip("slow");\n')"
    assert_equals "a skipped xUnit test is found" "1 skipped-test" "$(print_rules Core.Tests/A.cs '[Fact(Skip = "slow")]\n')"
    assert_equals "a skipped xUnit test whose name holds a bracket is found" "1 skipped-test" "$(print_rules Core.Tests/A.cs '[Fact(DisplayName = "adds (slow)", Skip = "slow")]\n')"
    assert_equals "an ignored test in a list of attributes is found" "1 skipped-test" "$(print_rules tests/ATests.cs '[Test, Ignore("slow")]\n')"
    assert_equals "an ignored test is found" "1 skipped-test" "$(print_rules tests/ATests.cs '[Ignore("slow")]\n')"
    assert_equals "every way to focus or skip a call is found" "16 skipped-test" \
        "$(count_findings tests/a.test.ts {describe,it,suite,test}.{only,skip,skipIf,todo}'("adds")')"
    assert_equals "every short name for a focused or skipped test is found" "5 skipped-test" \
        "$(count_findings tests/a.test.ts {fdescribe,fit,xdescribe,xit,xtest}'("adds")')"
    assert_equals "every option that focuses or skips is found" "3 skipped-test" \
        "$(count_findings tests/a.test.ts 'test("adds", { '{only,skip,todo}': true });')"
    assert_equals "every other way to skip is found" "4 skipped-test" \
        "$(count_findings tests/a.test.ts 't.todo("slow");' '[Theory(Skip = "slow")]' '[Explicit]' '[Ignore]')"
    assert_equals "a skipped test in a fixture is fine" "" "$(print_rules tests/fixtures/a.test.ts 'it.skip("adds");\n')"
    assert_equals "code outside tests may skip" "" "$(print_rules src/a.ts 'it.skip("adds");\n')"
    assert_equals "a function named fit is fine" "" "$(print_rules tests/a.test.ts 'const curve = fit(points);\n')"
}

test_secrets() {
    assert_equals "a private key is found in any file" "1 secret" "$(print_rules notes.txt "-----BEGIN RSA PRIV""ATE KEY-----\n")"
    assert_equals "a GitHub token is found" "1 secret" "$(print_rules docs/a.md "${FAKE_TOKEN}\n")"
    assert_equals "an Anthropic key is found" "1 secret" "$(print_rules a.txt "sk-""ant-api03-${FAKE_LETTERS:0:32}\n")"
    assert_equals "an Anthropic key that is one letter short is fine" "" "$(print_rules a.txt "sk-""ant-api03-${FAKE_LETTERS:0:31}\n")"
    assert_equals "an Anthropic key of real length is found" "1 secret" "$(print_rules a.txt "sk-""ant-api03-${FAKE_LETTERS}${FAKE_LETTERS}\n")"
    assert_equals "every kind of GitHub token is found" "5 secret" "$(count_findings a.txt gh{o,p,r,s,u}"_${FAKE_LETTERS}")"
    assert_equals "a fine-grained GitHub token is found" "1 secret" "$(print_rules a.json "github_""pat_${FAKE_LETTERS:0:22}\n")"
    assert_equals "a fine-grained GitHub token that is one letter short is fine" "" "$(print_rules a.json "github_""pat_${FAKE_LETTERS:0:21}\n")"
    assert_equals "a token of a GitHub App with its number and dots is found" "1 secret" "$(print_rules a.txt "gh""s_12345_${FAKE_LETTERS:0:10}.${FAKE_LETTERS:0:10}.${FAKE_LETTERS:0:8}\n")"
    assert_equals "such a token that is one letter short is fine" "" "$(print_rules a.txt "gh""s_12345_${FAKE_LETTERS:0:10}.${FAKE_LETTERS:0:10}.${FAKE_LETTERS:0:7}\n")"
    assert_equals "a Google key is found in a fixture" "1 secret" "$(print_rules tests/fixtures/a.json "AI""za${FAKE_LETTERS:0:35}\n")"
    assert_equals "a Google key that is one letter short is fine" "" "$(print_rules a.json "AI""za${FAKE_LETTERS:0:34}\n")"
    assert_equals "an AWS key is found" "1 secret" "$(print_rules a.yml "key: AK""IA${FAKE_CAPITALS}\n")"
    assert_equals "a temporary AWS key is found" "1 secret" "$(print_rules a.yml "key: AS""IA${FAKE_CAPITALS}\n")"
    assert_equals "an AWS key that is one letter short or long is fine" "" "$(print_rules a.yml "key: AK""IA${FAKE_CAPITALS%A}\nkey: AK""IA${FAKE_CAPITALS}A\n")"
    assert_equals "a GitHub token that is one letter short is fine" "" "$(print_rules a.yml "${FAKE_TOKEN%a}\n")"
    assert_equals "a short text with the same start is fine" "" "$(print_rules a.yml "gh""p_short AK""IA1\n")"
}

test_secret_in_file_that_is_no_text() {
    assert_equals "a key after a zero byte is found" "1 secret" "$(print_rules a.bin "a\\0000 ${FAKE_TOKEN}\n")"
    assert_equals "a key ID of AWS between two zero bytes is found" "1 secret" "$(print_rules a.bin "region\\0000AKIA${FAKE_CAPITALS}\\0000eu\n")"
    iconv -f UTF-8 -t UTF-16LE <<< "${FAKE_TOKEN}" > "${REPOSITORY}/a.txt"
    assert_equals "a key in UTF-16 is found" "a.txt:1: secret" "$(print_findings | cut -d : -f 1-3)"
}

test_secret_in_file_name() {
    assert_equals "a key in the name of an empty file is found" "0 secret" "$(print_rules "${FAKE_TOKEN}.txt" '')"

    touch "${REPOSITORY}/${FAKE_TOKEN}.txt" "${REPOSITORY}/a.txt"
    seq 40 > "${REPOSITORY}/lines.txt"
    git -C "${REPOSITORY}" add --all
    git -C "${REPOSITORY}" commit --quiet --message "a file with a bad name"
    git -C "${REPOSITORY}" mv lines.txt "${FAKE_TOKEN}.lines"
    assert_equals "a key in the new name of a file is found" "file name:0: secret" "$(print_findings | cut -d : -f 1-3)"
}

test_deleted_file_with_secret_in_its_name() {
    touch "${REPOSITORY}/${FAKE_TOKEN}.txt"
    git -C "${REPOSITORY}" add --all
    git -C "${REPOSITORY}" commit --quiet --message "a file with a bad name"
    git -C "${REPOSITORY}" rm --quiet "${FAKE_TOKEN}.txt"

    assert_equals "taking out a file with a key in its name is fine" "" "$(print_findings)"
}

# The length of a real key, which is longer than the least that the script looks for.
test_long_secret_is_not_printed() {
    local findings key
    for key in "AI""za${FAKE_LETTERS}" "gh""p_${FAKE_LETTERS}" "gh""s_12345_${FAKE_LETTERS}.${FAKE_LETTERS}" "github_""pat_${FAKE_LETTERS}" "sk-""ant-api03-${FAKE_LETTERS}"; do
        echo "debugger;" > "${REPOSITORY}/${key}${FAKE_LETTERS}LASTLETTERS.ts"
    done
    findings="$(print_findings)"

    assert_equals "each file has a finding for its name and one for its line" "10" "$(grep -c '' <<< "${findings}")"
    assert_equals "no finding prints the end of a long key" "0" "$(grep -c "LASTLETTERS" <<< "${findings}")"
}

test_secret_is_not_printed() {
    local findings
    echo "${FAKE_TOKEN}" > "${REPOSITORY}/a.txt"
    echo "debugger;" > "${REPOSITORY}/${FAKE_TOKEN}.ts"
    echo "// TODO(sk-""ant-api03-${FAKE_LETTERS}): later" > "${REPOSITORY}/a.ts"
    findings="$(print_findings)"

    assert_equals "each of the findings is there" "5" "$(grep -c '' <<< "${findings}")"
    assert_equals "no finding prints a key" "0" "$(grep -c "${FAKE_LETTERS}" <<< "${findings}")"
}

test_env_files() {
    printf 'KEY=1\n' > "${REPOSITORY}/.env"
    assert_equals "an .env file is found" ".env: env-file" "$(print_findings | cut -d : -f 1-2)"
    mkdir -p "${REPOSITORY}/api"
    touch "${REPOSITORY}/api/.env.local"
    assert_equals "an empty .env.local in a folder is found" "api/.env.local: env-file" "$(print_findings | cut -d : -f 1-2)"
    printf 'KEY=fake\n' > "${REPOSITORY}/.env.example"
    assert_equals ".env.example is fine" "" "$(print_findings)"
}

test_deleted_env_file() {
    printf 'KEY=1\n' > "${REPOSITORY}/.env"
    git -C "${REPOSITORY}" add --all
    git -C "${REPOSITORY}" commit --quiet --message "an .env file"
    git -C "${REPOSITORY}" rm --quiet .env

    assert_equals "taking an .env file out is fine" "" "$(print_findings)"
}

test_way_out() {
    assert_equals "a reason on the same line lets a finding through" "" \
        "$(print_rules src/a.ts 'console.log(help); // check-ignore(debug-code): the output of the command\n')"
    assert_equals "a reason on the line above lets a finding through" "" \
        "$(print_rules src/a.ts '// check-ignore(debug-code): the output of the command\nconsole.log(help);\n')"
    assert_equals "a reason in a JSX comment on the line above lets a finding through" "" \
        "$(print_rules src/a.tsx '{/* check-ignore(debug-code): the output of the command */}\n{console.log(help)}\n')"
    assert_equals "a reason lets a banned name through" "" \
        "$(print_rules src/a.ts '// check-ignore(banned-name): the name that the library asks for\nclass Handler {}\n')"
    assert_equals "a reason lets a skipped test through" "" \
        "$(print_rules tests/a.test.ts 'it.skip("adds"); // check-ignore(skipped-test): runs only on Linux\n')"
    assert_equals "a reason in a comment of a script lets a finding through" "" \
        "$(print_rules scripts/a.sh '# check-ignore(todo): the name of a list\n# TODO later\n')"
    assert_equals "a reason in a comment of SQL lets a finding through" "" \
        "$(print_rules migrations/1.sql '-- check-ignore(todo): the name of a list\n-- TODO later\n')"
    assert_equals "a reason inside an empty catch lets it through" "" \
        "$(print_rules src/a.ts '} catch {\n    // check-ignore(empty-catch): the file may be gone\n}\n')"
    assert_equals "a reason above an empty catch lets it through" "" \
        "$(print_rules src/a.ts '// check-ignore(empty-catch): the file may be gone\ntry { run(); } catch {}\n')"
    assert_equals "a reason in a Razor comment on the line above lets a finding through" "" \
        "$(print_rules Pages/a.razor '@* check-ignore(debug-code): the output of the command *@\n@{ Console.WriteLine(help); }\n')"
    assert_equals "a reason in an HTML comment on the line above lets a finding through" "" \
        "$(print_rules Pages/a.razor '<!-- check-ignore(debug-code): the output of the command -->\n@{ Console.WriteLine(help); }\n')"
    assert_equals "a reason at the end of the line of an empty catch lets it through" "" \
        "$(print_rules src/a.ts 'try { run(); } catch {} // check-ignore(empty-catch): the file may be gone\n')"
    assert_equals "a reason on an unchanged line above an added line lets it through" "" \
        "$(print_findings_after_change src/a.ts '// check-ignore(debug-code): the output of the command\nrun();\n' '// check-ignore(debug-code): the output of the command\nconsole.log(help);\nrun();\n')"
    assert_equals "a way out without a reason does not count" "1 debug-code" "$(print_rules src/a.ts 'console.log(help); // check-ignore(debug-code):\n')"
    assert_equals "a way out for another rule does not count" "1 debug-code" "$(print_rules src/a.ts 'console.log(help); // check-ignore(todo): the output\n')"
    assert_equals "a way out reaches one line only" "3 debug-code" \
        "$(print_rules src/a.ts '// check-ignore(debug-code): the output of the command\nconsole.log(help);\nconsole.log(help);\n')"
    assert_equals "a way out at the end of a line does not reach the next one" "2 debug-code" \
        "$(print_rules src/a.ts 'console.log(help); // check-ignore(debug-code): the output\nconsole.log(help);\n')"
    assert_equals "a key has no way out" "1 secret" "$(print_rules a.ts "// check-ignore(secret): fake ${FAKE_TOKEN}\n")"
}

test_paths() {
    assert_equals "a file name with a space is read" "1 debug-code" "$(print_rules 'src/a name.ts' 'debugger;\n')"
    assert_equals "a file name with a quote is read" "1 debug-code" "$(print_rules 'src/a"name.ts' 'debugger;\n')"
    echo "debugger;" > "${REPOSITORY}/é.ts"
    assert_equals "a file name with an accent is printed as it is" "é.ts:1" "$(print_findings | cut -d : -f 1-2)"
}

test_line_numbers() {
    mkdir -p "${REPOSITORY}/src"
    seq 40 > "${REPOSITORY}/src/lines.ts"
    git -C "${REPOSITORY}" add --all
    git -C "${REPOSITORY}" commit --quiet --message "forty lines"
    { seq 10; echo "debugger;"; seq 11 30; seq 33 40; echo "debugger;"; } > "${REPOSITORY}/src/lines.ts"

    assert_equals "each finding names its line in the new file" "src/lines.ts:11,src/lines.ts:40" \
        "$(print_findings | cut -d : -f 1-2 | paste -s -d , -)"
}

test_settings_of_a_person() {
    local settings="${WORK_DIRECTORY}/settings"
    printf '[color]\n ui = always\n[diff]\n context = 0\n external = false\n interHunkContext = 9\n mnemonicPrefix = true\n noprefix = true\n suppressBlankEmpty = true\n' > "${settings}"
    mkdir -p "${REPOSITORY}/src"
    printf 'first();\n\n' > "${REPOSITORY}/src/a.ts"
    git -C "${REPOSITORY}" add --all
    git -C "${REPOSITORY}" commit --quiet --message "an empty line"

    # The empty line stands unchanged above the new one, because git can print it in two ways.
    assert_equals "a person's own diff settings change nothing" "3 debug-code" \
        "$(GIT_CONFIG_GLOBAL="${settings}" GIT_EXTERNAL_DIFF=false print_rules src/a.ts 'first();\n\ndebugger;\n')"
}

run_tests
