# Scenarios WK*: the ratchet script's own defects and the rows that count the ways to weaken a check. Sourced by ../proof.sh with
# its helpers. Each block builds its scratch repositories under "$ROOT/wk..."; ROOT is put back at the end.

WK_SAVED_ROOT="$ROOT"

# wk_fixture <name>: a fresh fixture of proof.sh in its own folder, the working directory in its work tree
wk_fixture() {
    ROOT="$WK_SAVED_ROOT/wk-$1"
    mkdir -p "$ROOT"
    build_fixture
}

# wk_row <line>: put a row into the table of the working copy, below the todo row
wk_row() {
    ROW="$1" awk '{ print } /^todo +max/ { print ENVIRON["ROW"] }' scripts/ci-ratchets.sh > scripts/ci-ratchets.tmp
    cat scripts/ci-ratchets.tmp > scripts/ci-ratchets.sh
    command rm scripts/ci-ratchets.tmp
}

# wk_base <message>: commit what is in the work tree on main and push it, so it is the merge base of the next branch
wk_base() {
    commit "$1"
    git push -q origin main
}

# ---------------------------------------------------------------- the base has the script but no kit-config.sh
wk_fixture config
git rm -q scripts/kit-config.sh
wk_base "PROJ-6 chore: a base without kit-config.sh"
branch wk01
cp "$KIT/tools/kit-config.sh" scripts/
fill_placeholders
commit "PROJ-6 chore: add kit-config.sh"
check_php WK01 "base with the ratchet script and without kit-config.sh: the run compares instead of stopping with 128" 0 '^todo +down +1 +1 +\+0 +ok' ratchets

# ---------------------------------------------------------------- a row whose path is the whole tree
wk_fixture dot
wk_row 'dot-row                                max  grep   .,:(exclude)*ci-ratchets.sh  WKMARK'
wk_base "PROJ-6 chore: a row over the whole tree"
branch wk02
mkdir -p notes
printf 'WKMARK\n' > notes/a.txt
commit "PROJ-6 chore: one mark"
check_php WK02 "a row whose path is . counts the whole tree" fail '^dot-row +down +0 +1 +\+1 +FAILS' ratchets
branch wk03
edit scripts/ci-ratchets.sh 's/^SOURCE_PATHS=.*$/SOURCE_PATHS="."/'
printf '<?php\n' > outside.php
commit "PROJ-6 chore: the whole tree as the source path"
check WK03 "SOURCE_PATHS=. covers every file: --uncovered lists nothing" 0 '^$' ratchets --uncovered

# ---------------------------------------------------------------- typed class constants, underscores in numbers
wk_fixture methods
mkdir -p lists
printf '<?php\n\nfinal class Allow\n{\n    private const array ALLOWED = ["a", "b"];\n\n    public const ?int LIMIT = 1;\n}\n' > lists/Allow.php
printf 'limit: 20_000\n' > lists/limit.txt
wk_row 'typed-list                             max  const  lists/Allow.php  ALLOWED,LIMIT'
wk_row 'big-number                             min  number lists/limit.txt  limit: ([0-9]+)'
wk_base "PROJ-6 chore: rows over a typed constant and a number with a separator"
check_php WK04 "the const method reads typed class constants" 0 '^typed-list max 3$' ratchets --head
check_php WK05 "the number method reads 20_000 as 20000" 0 '^big-number min 20000$' ratchets --head

# ---------------------------------------------------------------- query methods are no skipped tests
wk_fixture skips
branch wk06
printf '<?php\n\nit("pages", function (): void {\n    expect(User::query()->skip(10)->take(5)->get())->toBeEmpty();\n    $rows = User::query()\n        ->skip($this->offset)\n        ->get();\n    expect(collect($rows)->skipWhile(fn ($row) => $row === null))->toBeEmpty();\n});\n' > tests/Unit/PageTest.php
printf '<?php\n\nnamespace App\\Services;\n\nfinal class Fitter\n{\n    public function fit(int $width): int\n    {\n        return $width;\n    }\n}\n' > app/Services/Fitter.php
printf 'export function fit(bounds: number): number {\n    return bounds;\n}\n\nfit(1);\n' > resources/js/hooks/fit.ts
commit "PROJ-6 test: paging with skip, and a method named fit"
check_php WK06 "->skip(10), ->skip(\$offset) and ->skipWhile() are no skipped tests" 0 '^test-skip +down +0 +0 +\+0 +ok' ratchets
check_php WK07 "a function named fit is no focused test" 0 '^frontend-test-skip +down +0 +0 +\+0 +ok' ratchets

# ---------------------------------------------------------------- two rows that exclude the same file
wk_fixture excl
wk_row 'mark-a                                 max  grep   app,:(exclude)lists/skip.txt  MARKA'
wk_row 'mark-b                                 max  grep   app,:(exclude)lists/skip.txt  MARKB'
printf 'mark-a 1 MARKA\nmark-b 1 MARKB\n' > "$ROOT/cases.txt"
check_php WK08 "self-test: two rows that exclude the same file are both tested" 0 'Self-test: [0-9]+ cases run, 0 wrong' "$SHELL_BIN" scripts/ci-ratchets.sh --self-test "$ROOT/cases.txt"

# ---------------------------------------------------------------- a table in the older form: read -r -d '' RATCHETS <<'TABLE'
wk_fixture old
cat > scripts/ci-ratchets.sh <<'OLD'
#!/usr/bin/env bash
set -euo pipefail
read -r -d '' RATCHETS <<'TABLE' || true
# name  direction  method  paths  spec
todo                 max  grep   app  TODO
audit-ignore         max  json   composer.json  count((array) ($d['config']['audit']['ignore'] ?? []))
level                min  value  coverage.yml  threshold:\s*(\d+)
own-old-row          max  value  coverage.yml  threshold:\s*(\d+)
TABLE
OLD
wk_base "PROJ-6 chore: a ratchet script of the project's own"
branch wk09
cp "$KIT/tools/ci-ratchets.sh" scripts/
printf '<?php\n// TODO one more\n' > app/Services/More.php
commit "PROJ-6 chore: move to the kit's script

[ratchet: script] move to the kit"
check_php WK09 "an older table form is read: a row the base had is compared, not new" fail '^todo +down +1 +2 +\+1 +FAILS' ratchets
check_php WK10 "an older table's row with a method this script lacks is counted with the head's definition" fail '^audit-ignore +down +0 +0 +\+0 +redefined, FAILS' ratchets
check_php WK11 "a removed row of the older table that cannot be counted still needs its tag" fail '^own-old-row +- +\? +- +- +removed, FAILS' ratchets
branch wk12
cp "$KIT/tools/ci-ratchets.sh" scripts/
commit "PROJ-6 chore: move to the kit's script

[ratchet: script] move to the kit
[ratchet: todo] the kit's paths
[ratchet: audit-ignore] the kit's method
[ratchet: level] dropped
[ratchet: own-old-row] dropped"
check_php WK12 "with one tag line per row the move to the kit's table passes" 0 '^todo +down +1 +1 +\+0 +redefined, allowed' ratchets

# ---------------------------------------------------------------- --head says that it compares nothing
wk_fixture head
check WK13 "--head says on standard error that it compares nothing" 0 '^Ratchets: --head only prints the counts; it compares nothing' "$SHELL_BIN" -c "'$SHELL_BIN' scripts/ci-ratchets.sh --head 2>&1 > /dev/null"

# ---------------------------------------------------------------- the rows that count a way to weaken a check
wk_fixture rows
mkdir -p tests/Support/Architecture .github scripts/init
cat > phpunit.xml <<'XML'
<phpunit failOnRisky="true" failOnWarning="true">
    <testsuites><testsuite name="Unit"><directory>tests/Unit</directory></testsuite><testsuite name="Feature"><directory>tests/Feature</directory></testsuite></testsuites>
    <source><include><directory>app</directory></include></source>
</phpunit>
XML
printf 'export default {\n    test: {\n        include: ["resources/js/**/*.test.ts"],\n        coverage: {\n            exclude: ["resources/js/app.tsx"],\n            thresholds: { statements: 100, branches: 100, functions: 100, lines: 100 },\n        },\n    },\n};\n' > vitest.config.ts
printf '{\n    "compilerOptions": { "strict": true, "skipLibCheck": true },\n    "include": ["resources/js/**/*.ts"]\n}\n' > tsconfig.json
printf 'parameters:\n    level: 10\n    checkMissingOverrideMethodAttribute: true\n    noEnvCallsOutsideOfConfig: true\n    type_coverage:\n        return: 100\n    paths:\n        - app\n        - config\n' > phpstan.neon
printf 'includes:\n    - phpstan.neon\n' > phpstan-tests.neon
printf '{"preset": "laravel", "rules": {}}\n' > pint.json
printf 'resources/js/types/generated.ts\n' > .prettierignore
printf '{"project": ["resources/js/**/*.ts", "!resources/js/types/generated.ts"]}\n' > knip.json
printf '{"private": true, "scripts": {"test": "vitest run"}}\n' > package.json
printf 'Type coverage runs with `--min=100`.\n' > scripts/init/ci.md.stub
edit scripts/ci-ratchets.sh 's/^UNCOUNTED_PATHS="/UNCOUNTED_PATHS="vitest.config.ts?,/'
wk_base "PROJ-6 chore: the configs of the checks"
check_php WK20 "the rows measure the configs of the base: coverage thresholds, test includes, excludes, analyser paths and minimums" 0 '^frontend-coverage-thresholds min 40000$' ratchets --head
check_php WK21 "a --min= in a .stub of the scripts is not counted by type-coverage-minimums" 0 '^type-coverage-minimums min 10000$' ratchets --head

# wk_weaken <id> <row> <scenario> <command that weakens>: the change must fail the row
wk_weaken() {
    branch "wk-$1"
    eval "$4"
    commit "PROJ-6 chore: weaken a check"
    check_php "$1" "$3" fail "^$2 +(up|down) .* FAILS" ratchets
}
wk_weaken WK22 frontend-coverage-thresholds "a lowered vitest coverage threshold fails" "edit vitest.config.ts 's/branches: 100/branches: 90/'"
wk_weaken WK23 frontend-test-excludes "a new vitest coverage exclude fails" "edit vitest.config.ts 's#exclude: \[#exclude: [\"resources/js/hooks/**\", #'"
wk_weaken WK24 frontend-test-includes "a removed vitest include fails" "edit vitest.config.ts 's#include: \[\"resources/js/\*\*/\*.test.ts\"\],#include: [],#'"
wk_weaken WK25 frontend-test-timeouts "a raised test timeout fails" "edit vitest.config.ts 's/include:/testTimeout: 30_000, include:/'"
wk_weaken WK26 test-runner-includes "a test suite dropped from phpunit.xml fails" "edit phpunit.xml 's#<testsuite name=\"Feature\"><directory>tests/Feature</directory></testsuite>##'"
wk_weaken WK27 test-runner-excludes "a new exclude in phpunit.xml fails" "edit phpunit.xml 's#<directory>app</directory></include>#<directory>app</directory></include><exclude><directory>app/Services</directory></exclude>#'"
wk_weaken WK28 test-runner-flags "a test run that leaves a group out fails" "edit package.json 's/vitest run/vitest run --passWithNoTests/'"
wk_weaken WK29 test-strictness "a strictness switch removed from phpunit.xml fails" "edit phpunit.xml 's/ failOnWarning=\"true\"//'"
wk_weaken WK30 analyser-paths "a path dropped from the analyser fails" "edit phpstan.neon '/- config/d'"
wk_weaken WK31 analyser-exclude-paths "an excluded analyser path fails" "printf '    excludePaths:\n        - app/Services\n' >> phpstan.neon"
wk_weaken WK32 analyser-local-includes "a new local include of the analyser fails" "printf 'includes:\n    - ignores.neon\n' >> phpstan.neon"
wk_weaken WK33 type-coverage-minimums "a lowered type coverage fails" "edit phpstan.neon 's/return: 100/return: 90/'"
wk_weaken WK34 tsconfig-include "a folder dropped from tsconfig include fails" "edit tsconfig.json 's#\"include\": \[.*\]#\"include\": []#'"
wk_weaken WK35 tsconfig-exclude "a new tsconfig exclude fails" "edit tsconfig.json 's#\"include\"#\"exclude\": [\"resources/js/legacy\"], \"include\"#'"
wk_weaken WK36 tsconfig-flags-off "a strictness flag switched off fails" "edit tsconfig.json 's/\"strict\": true,/\"strict\": true, \"strictNullChecks\": false,/'"
wk_weaken WK37 formatter-excludes "a formatter exclude fails" "edit pint.json 's/\"rules\": \{\}/\"rules\": {}, \"notPath\": [\"app\"]/'"
wk_weaken WK38 format-ignores "a new formatter ignore line fails" "printf 'resources/js/hooks\n' >> .prettierignore"
wk_weaken WK39 unused-code-ignores "an ignore list of the unused-code tool fails" "edit knip.json 's/^\{/{\"ignoreDependencies\": [\"a\"], /'"
wk_weaken WK40 unused-code-off "a rule of the unused-code tool switched off fails" "edit knip.json 's/^\{/{\"rules\": {\"files\": \"off\"}, /'"
wk_weaken WK41 tool-inline-ignores "an inline formatter ignore fails" "printf '// prettier-ignore\nexport const a = 1;\n' > resources/js/hooks/use-a.ts"
wk_weaken WK42 secret-scan-ignores "a new secret-scan ignore fails" "printf 'abc:app/a.php:generic-api-key:1\n' > .gitleaksignore"
wk_weaken WK43 secret-scan-allowlists "a secret-scan allowlist fails" "printf '[allowlist]\npaths = [\"tests/\"]\n' > .gitleaks.toml"
wk_weaken WK44 secret-scan-inline-allow "an inline secret-scan allow fails" "printf '<?php\n\$k = 1; // gitleaks:allow\n' > app/Services/Key.php"
wk_weaken WK45 audit-overrides "an audit level override fails" "printf 'audit-level=critical\n' > .npmrc"
wk_weaken WK46 package-overrides "a package override fails" "edit package.json 's/\"private\": true,/\"private\": true, \"overrides\": {\"a\": \"1.0.0\"},/'"
wk_weaken WK47 ci-lint-disable "a disabled shell lint fails" "printf '# shellcheck disable=SC2086\n' > scripts/deploy.sh"
wk_weaken WK48 guard-exemptions "an exemption list in a guard fails" "mkdir -p tests/Support/Architecture && printf '<?php\n\nfinal class Guard\n{\n    private const array ALLOWED = [\"app/a.php\"];\n}\n' > tests/Support/Architecture/Guard.php"

branch wk-tag
printf 'resources/js/hooks\n' >> .prettierignore
commit "PROJ-6 chore: one more ignore

[ratchet: format-ignores] generated files
[ratchet: script] the formatter's ignore file"
printf '[allowlist]\n' > .gitleaks.toml
commit "PROJ-6 chore: allow the test keys

[ratchet: secret-scan-allowlists] test keys only
[ratchet: script] the secret scanner's config"
check_php WK49 "a tagged weakening passes, also for a new row at 0" 0 '^secret-scan-allowlists +down +0 +1 +\+1 +allowed' ratchets

# ---------------------------------------------------------------- the dashboard at the end state
branch wk-final
check_php WK50 "--final does not fail a row that holds the size of a config" fail '^ratchet +format-ignores +1 +- +held \(a config' dashboard --final --offline

branch wk-final2
mkdir -p tests/Support/Architecture
printf '<?php\n\nfinal class Guard\n{\n    private const array ALLOWED = ["app/a.php"];\n}\n' > tests/Support/Architecture/Guard.php
commit "PROJ-6 chore: a guard with its list"
check_php WK50b "--final holds the exemption list a guard already has" fail '^ratchet +guard-exemptions +1 +- +held \(a config' dashboard --final --offline

# ---------------------------------------------------------------- tool configs are guarded files
branch wk-guard
printf '    reportAnyTypeWideningInVarTag: true\n' >> phpstan.neon
commit "PROJ-6 chore: a config change"
check_php WK51 "a changed tool config needs the script tag" fail 'Script: phpstan\.neon changed\. FAILS' ratchets
branch wk-guard2
edit package.json 's/vitest run/vitest run --coverage/'
commit "PROJ-6 chore: a manifest change

[ratchet: script] run coverage"
check_php WK52 "with the tag the manifest change passes" 0 'Script: package\.json changed, allowed' ratchets

# wk_guard_set: every literal guarded config of GUARDED_FILES has a rule in ci/CODEOWNERS.example
wk_guard_set() {
    local path missing=0
    for path in $(sed -n 's/^GUARDED_FILES="\(.*\)"$/\1/p' "$KIT/tools/ci-ratchets.sh" | tr ',' ' '); do
        path="${path%\?}"
        case "$path" in scripts/* | docs/*) continue ;; esac
        grep -q -E -e "^/$(printf '%s' "$path" | sed 's/[.]/\\./g')/? <owner>\$" "$KIT/ci/CODEOWNERS.example" || { echo "no code-owner rule for $path"; missing=1; }
    done
    [ "$missing" -eq 0 ] && echo "every guarded file has a code owner"
}
check WK53 "every guarded file outside scripts/ has a rule in ci/CODEOWNERS.example" 0 'every guarded file has a code owner' wk_guard_set

# wk_own_scripts: the kit's own scripts, copied into a project, add nothing to the rows that read its CI files for a silenced step
wk_own_scripts() {
    "$SHELL_BIN" scripts/ci-ratchets.sh --head 2> /dev/null | grep -E '^(ci-skipped-steps|audit-overrides|test-runner-flags|secret-scan-inline-allow) '
}
branch wk-own
check_php WK53b "the kit's own scripts are counted by no row for a silenced step, flag or override" 0 '^ci-skipped-steps max 0$' wk_own_scripts

# ---------------------------------------------------------------- upgrading: a new row does not turn a run red
wk_fixture upgrade
# The rows this version adds are cut out of the project's script into a file and put back in the upgrade.
awk -v cut="$ROOT/new-rows" '/^(frontend-coverage-thresholds|frontend-test-(includes|excludes|timeouts)|test-runner-|test-strictness|analyser-(paths|exclude-paths|extensions|local-includes)|type-coverage|tsconfig-|formatter-excludes|format-ignores|unused-code|tool-inline|secret-scan|audit-overrides|package-overrides|ci-lint|guard-exemptions)/ && $2 ~ /^(max|min)$/ { print > cut; next } { print }' scripts/ci-ratchets.sh > scripts/old.tmp
cat scripts/old.tmp > scripts/ci-ratchets.sh
command rm scripts/old.tmp
printf '{"private": true, "overrides": {"a": "1"}}\n' > package.json
printf 'x\n' > .prettierignore
wk_base "PROJ-6 chore: the table before the new rows"
check_php WK54 "a project that keeps its old table passes the self-test: the cases of rows it lacks are skipped" 0 'Self-test: [0-9]+ cases run, 0 wrong' "$SHELL_BIN" scripts/ci-ratchets.sh --self-test
branch wk-upgrade
awk -v add="$ROOT/new-rows" '/^ci-skipped-steps +max/ { while ((getline line < add) > 0) print line } { print }' scripts/ci-ratchets.sh > scripts/new.tmp
cat scripts/new.tmp > scripts/ci-ratchets.sh
command rm scripts/new.tmp
commit "PROJ-6 chore: take the new rows

[ratchet: script] add the rows"
check_php WK55 "the pull request that adds the rows passes: each is a new row, counted and not compared" 0 '^package-overrides +down +1 +1 +\+0 +new row' ratchets

ROOT="$WK_SAVED_ROOT"
