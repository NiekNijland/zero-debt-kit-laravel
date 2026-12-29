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
commit "PROJ-6 chore: add kit-config.sh

[ratchet: script] the shared settings
[ratchet: ci-lint-disable] the reasoned directive of kit-config.sh"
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
check_php WK52 "with the tag the manifest change passes" 0 'Script: package\.json can weaken a check, allowed' ratchets

# wk_guard_set: every literal guarded config of GUARDED_FILES has a rule in ci/CODEOWNERS.example
wk_guard_set() {
    local path missing=0
    for path in $(sed -n 's/^GUARDED_FILES="\(.*\)"$/\1/p' "$KIT/tools/ci-ratchets.sh" | tr ',' ' '); do
        path="${path%\?}"
        case "$path" in scripts/* | docs/*) continue ;; esac
        grep -q -E -e "^/$(printf '%s' "$path" | sed 's/[.]/\\./g')/? <owner>\$" "$KIT/ci/CODEOWNERS.example" || { echo "no code-owner rule for $path"; missing=1; }
    done
    # The files that need no tag to shrink keep a human reader.
    for path in phpstan-baseline.neon eslint-suppressions.json baselines .gitleaksignore composer.json package.json; do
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

# ---------------------------------------------------------------- what needs no tag, and what a tag is still needed for
# sh_files <neon> <suppressions> <keyed> <gitleaksignore> <package.json> <composer.json> <budgets>
sh_files() {
    mkdir -p baselines
    printf 'parameters:\n    ignoreErrors:\n%b' "$1" > phpstan-baseline.neon
    printf '%s\n' "$2" > eslint-suppressions.json
    printf '%b' "$3" > baselines/types.txt
    printf '%b' "$4" > .gitleaksignore
    printf '%s\n' "$5" > package.json
    printf '%s\n' "$6" > composer.json
    printf '%s\n' "$7" > scripts/bundle-budgets.json
}
SH_A='        -\n            message: "#a#"\n            count: 2\n            path: app/A.php\n'
SH_B='        -\n            message: "#b#"\n            count: 1\n            path: app/B.php\n'
SH_C='        -\n            message: "#c#"\n            count: 1\n            path: app/C.php\n'
SH_SUP='{"a.ts": {"no-any": {"count": 2}}, "b.ts": {"no-any": {"count": 1}}}'
SH_PKG='{"private": true, "scripts": {"test": "vitest run"}, "dependencies": {"a": "1.0.0"}, "devDependencies": {"lint": "1.0.0"}}'
SH_COM='{"config": {"audit": {"ignore": []}}, "require": {"x/y": "^1"}, "require-dev": {"x/strict": "^1"}, "scripts": {"test": ["pest", "pest --group=arch"]}}'
SH_BUD='{"build": "public/build", "pages": {"folder": "p", "match": "x"}, "budgets": {"p/a": 100}, "exempt": {}, "deferred": ["chart"], "forbidden": []}'
sh_base() {
    sh_files "$SH_A$SH_B" "$SH_SUP" 'a.ts: x\nb.ts: y\n' '# note\none\ntwo\n' "$SH_PKG" "$SH_COM" "$SH_BUD"
}
wk_fixture shrink
sh_base
wk_base "PROJ-6 chore: baselines, manifests and budgets"

# sh_case <branch> <id> <scenario> <expected exit> <expected text> <command that edits the files>
sh_case() {
    local name="$1" id="$2" scenario="$3" want="$4" text="$5"
    shift 5
    branch "$name"
    "$@"
    commit "PROJ-6 chore: edit"
    check_php "$id" "$scenario" "$want" "$text" ratchets
}
sh_shrink() {
    sh_files '        -\n            message: "#a#"\n            count: 1\n            path: app/A.php\n' \
        '{"a.ts": {"no-any": {"count": 1}}}' 'a.ts: x\n' 'one\n' \
        '{"private": true, "scripts": {"test": "vitest run"}, "dependencies": {"a": "2.0.0", "b": "1.0.0"}, "devDependencies": {"lint": "3.0.0"}}' \
        '{"config": {"audit": {"ignore": []}}, "require": {"x/y": "^2"}, "require-dev": {"x/strict": "^2"}, "scripts": {"test": ["pest", "pest --group=arch"]}}' \
        '{"build": "public/build", "pages": {"folder": "p", "match": "x"}, "budgets": {"p/a": 90, "p/b": 500}, "exempt": {}, "deferred": ["vendor", "chart"], "forbidden": []}'
}
sh_case sh01 SH01 "shrunk baselines, bumped dependencies, a lower and a new budget need no tag" 0 '^lint-baseline +down +3 +1 +-2 +ok' sh_shrink
sh_swap_neon() { printf 'parameters:\n    ignoreErrors:\n%b' "$SH_A$SH_C" > phpstan-baseline.neon; }
sh_case sh02 SH02 "analyser baseline: one entry swapped for another, the same count, fails" fail 'phpstan-baseline\.neon has a new or widened entry\. FAILS without \[ratchet: analyser-baseline\]' sh_swap_neon
sh_widen() { edit phpstan-baseline.neon '/count: 1/d'; }
sh_case sh03 SH03 "analyser baseline: an entry that loses its count may match any number, so it fails" fail 'phpstan-baseline\.neon has a new or widened entry' sh_widen
sh_swap_lint() { printf '%s\n' '{"a.ts": {"no-any": {"count": 2}}, "c.ts": {"no-any": {"count": 1}}}' > eslint-suppressions.json; }
sh_case sh04 SH04 "lint suppressions: a count moved to another file fails" fail 'eslint-suppressions\.json has a new or widened entry\. FAILS without \[ratchet: lint-baseline\]' sh_swap_lint
sh_swap_keyed() { printf 'a.ts: x\nc.ts: z\n' > baselines/types.txt; }
sh_case sh05 SH05 "keyed baseline: one finding swapped for another fails" fail 'baselines/types\.txt has a new or widened entry\. FAILS without \[ratchet: type-baseline\]' sh_swap_keyed
sh_swap_ignore() { printf '# note\none\nthree\n' > .gitleaksignore; }
sh_case sh06 SH06 "secret-scan ignores: one fingerprint swapped for another fails" fail '\.gitleaksignore has a new or widened entry' sh_swap_ignore
sh_skip_group() { edit package.json 's/vitest run/vitest run --project unit/'; }
sh_case sh07 SH07 "package.json: a test script that runs less fails, no row sees it" fail 'package\.json can weaken a check\. FAILS without \[ratchet: script\]' sh_skip_group
sh_drop_command() { edit composer.json 's/, "pest --group=arch"//'; }
sh_case sh08 SH08 "composer.json: a command dropped from a script fails" fail 'composer\.json can weaken a check' sh_drop_command
sh_drop_tool() { edit composer.json 's/"x\/strict": "\^1"//'; }
sh_case sh09 SH09 "composer.json: a development dependency that is gone fails" fail 'the development dependency x/strict is gone' sh_drop_tool
sh_hook() { edit package.json 's/"test": "vitest run"/"test": "vitest run", "pretest": "rm tests"/'; }
sh_case sh10 SH10 "package.json: a new script hook fails" fail 'package\.json can weaken a check' sh_hook
sh_budget_up() { edit scripts/bundle-budgets.json 's/"p\/a": 100/"p\/a": 101/'; }
sh_case sh11 SH11 "bundle budgets: a higher budget fails" fail 'bundle-budgets\.json can weaken a check' sh_budget_up
sh_exempt() { edit scripts/bundle-budgets.json 's/"exempt": \{\}/"exempt": {"p\/a": "later"}/'; }
sh_case sh12 SH12 "bundle budgets: a new exemption fails" fail 'exempt > p/a' sh_exempt
sh_undefer() { edit scripts/bundle-budgets.json 's/\["chart"\]/[]/'; }
sh_case sh13 SH13 "bundle budgets: a deferred chunk taken off the list fails" fail 'deferred "chart" removed' sh_undefer
branch sh14
sh_swap_neon
sh_swap_lint
sh_budget_up
commit "PROJ-6 chore: edit

[ratchet: analyser-baseline] the file moved
[ratchet: lint-baseline] the file moved
[ratchet: script] the page grew"
check_php SH14 "the row's own tag allows a new baseline entry, the script tag a higher budget" 0 'bundle-budgets\.json can weaken a check, allowed' ratchets
for tool in jq node php; do
    branch "sh15-$tool"
    sh_swap_lint
    sh_skip_group
    commit "PROJ-6 chore: edit"
    if command -v "$tool" > /dev/null 2>&1; then
        check_php "SH15-$tool" "the same two failures with $tool as the JSON reader" fail 'package\.json can weaken a check' env RATCHET_JSON_TOOL="$tool" CHECK_BASE=main "$SHELL_BIN" scripts/ci-ratchets.sh
    fi
done
git checkout -q -f main
git clean -q -fd
cp "$KIT/tools/script-lint.sh" scripts/
wk_base "PROJ-6 chore: script-lint"
branch sh16b
edit scripts/script-lint.sh 's/^SHELL_SEVERITY=.*$/SHELL_SEVERITY="error"/'
commit "PROJ-6 chore: less lint"
check_php SH16 "a change to one of the new scripts needs the script tag" fail 'Script: scripts/script-lint\.sh changed\. FAILS' ratchets

# ---------------------------------------------------------------- a new file that weakens a check is a change
wk_fixture added
mkdir -p .github baselines app/Old
printf '<phpunit/>\n' > phpunit.xml.dist
printf '* @owner\n' > CODEOWNERS
printf 'parameters:\n    ignoreErrors:\n        -\n            message: "#a#"\n            count: 2\n            path: app/Old/A.php\n' > phpstan-baseline.neon
printf '{"app/Old/A.ts": {"no-any": {"count": 2}}}\n' > eslint-suppressions.json
printf 'app/Old/A.php: wrong type\napp/Old/B.php: wrong type\n' > baselines/types.txt
printf '{"lines": 80}\n' > baselines/coverage.json
printf '{"private": true, "devDependencies": {"lint": "^1.0.0"}}\n' > package.json
printf '<?php\n\nfinal class A\n{\n    public function handle(): int\n    {\n        return 1;\n    }\n}\n' > app/Old/A.php
edit scripts/ci-ratchets.sh 's/^SOURCE_PATHS=.*$/SOURCE_PATHS="app,bootstrap,config,database,routes,lang?"/'
wk_base "PROJ-6 chore: configs and baselines"
# wk_case <id> <scenario> <expected exit> <expected text> <command that edits the files>
wk_case() {
    branch "wk-$1"
    eval "$5"
    commit "PROJ-6 chore: edit"
    check_php "$1" "$2" "$3" "$4" ratchets
}
wk_case WK60 "a phpunit.xml that takes precedence over phpunit.xml.dist needs the script tag" fail 'Script: phpunit\.xml changed\. FAILS' "printf '<phpunit/>\n' > phpunit.xml"
wk_case WK61 "a new .github/CODEOWNERS beside CODEOWNERS needs the script tag" fail 'Script: \.github/CODEOWNERS changed\. FAILS' "mkdir -p .github && printf '* @other\n' > .github/CODEOWNERS"
wk_case WK62 "a new secret-scan config without useDefault needs the script tag" fail 'Script: \.gitleaks\.toml changed\. FAILS' "printf 'title = \"x\"\n' > .gitleaks.toml"
wk_case WK63 "a new .github/actionlint.yml needs the script tag" fail 'Script: \.github/actionlint\.yml changed\. FAILS' "mkdir -p .github && printf 'self-hosted-runner: {}\n' > .github/actionlint.yml"
wk_case WK64 "an emptied analyser baseline (ignoreErrors: []) is no new entry" 0 '^analyser-baseline +down +2 +0 +-2 +ok' "printf 'parameters:\n    ignoreErrors: []\n' > phpstan-baseline.neon"
wk_case WK65 "a keyed baseline moved into a new file fails" fail 'baselines/other\.txt has a new or widened entry\. FAILS without \[ratchet: type-baseline\]' "git mv baselines/types.txt baselines/other.txt"
wk_case WK66 "a raised floor in baselines/coverage.json is no new entry" 0 '^type-baseline +down +3 +3 +\+0 +ok' "printf '{\"lines\": 90}\n' > baselines/coverage.json"
wk_case WK67 "a development dependency swapped for a file: package fails" fail 'the development dependency lint now comes from \"file:tools/noop' "edit package.json 's#\\^1\\.0\\.0#file:tools/noop#'"
wk_case WK68 "a development dependency swapped for an npm: alias fails" fail 'now comes from \"npm:noop' "edit package.json 's#\\^1\\.0\\.0#npm:noop@1#'"
wk_move() {
    mkdir -p app/New
    git mv app/Old/A.php app/New/A.php
    edit phpstan-baseline.neon 's#app/Old/A\.php#app/New/A.php#'
    edit baselines/types.txt 's#app/Old/A\.php#app/New/A.php#'
}
wk_case WK69 "a renamed file whose baseline entries follow it needs no tag" 0 '^analyser-baseline +down +2 +2 +\+0 +ok' wk_move
wk_move_more() {
    wk_move
    edit phpstan-baseline.neon 's/count: 2/count: 3/'
}
wk_case WK70 "a renamed file whose entry allows one match more still fails" fail 'phpstan-baseline\.neon has a new or widened entry' wk_move_more
wk_case WK71 "an entry moved to a file that was not renamed still fails" fail 'baselines/types\.txt has a new or widened entry' "edit baselines/types.txt 's#app/Old/B\\.php#app/Old/C.php#'"

wk_second_row() {
    awk '{ print } $1 == "type-baseline" { sub(/^type-baseline/, "other-list"); print }' scripts/ci-ratchets.sh > wk-table
    cp wk-table scripts/ci-ratchets.sh
    rm wk-table
    git mv baselines/types.txt baselines/other.txt
}
wk_case WK77 "a second row beside the old one does not let entries move into a new file" fail 'baselines/other\.txt has a new or widened entry' wk_second_row

# ---------------------------------------------------------------- skipped and focused tests
wk_fixture spellings
wk_case WK72 "a Pest test skipped by a condition after its closure is counted" fail '^test-skip +down +0 +1 +\+1 +FAILS' "printf '<?php\n\nit(\"x\", function (): void {\n})->skip(\$condition);\n' > tests/Unit/SkipTest.php"
wk_case WK73 "fit() and xit() with a title from a variable are counted" fail '^frontend-test-skip +down +0 +2 +\+2 +FAILS' "printf 'fit(name, () => {});\nxit(title, async function () {});\n' > resources/js/hooks/use-thing.test.ts"
wk_case WK74 "a call of a function named fit is no focused test" 0 '^frontend-test-skip +down +0 +0 +\+0 +ok' "printf 'fit(bounds, options);\n' > resources/js/hooks/fit.ts"

# ---------------------------------------------------------------- the dashboard holds more config sizes
wk_fixture held
printf '{"exclude": ["resources/js/legacy"]}\n' > tsconfig.json
printf 'export default { test: { testTimeout: 30000 } };\n' > vitest.config.ts
edit scripts/ci-ratchets.sh 's/^UNCOUNTED_PATHS="/UNCOUNTED_PATHS="vitest.config.ts?,/'
wk_base "PROJ-6 chore: an exclude and a timeout"
check_php WK75 "--final holds the excludes of the type checker" fail '^ratchet +tsconfig-exclude +1 +- +held \(a config' dashboard --final --offline
check_php WK76 "--final holds the test timeouts" fail '^ratchet +frontend-test-timeouts +3000000 +- +held \(a config' dashboard --final --offline

# A first list: this fixture has no baselines/types.txt, the row is at 0 on the base.
wk_renamed_row() {
    edit scripts/ci-ratchets.sh 's/^type-baseline( +)max/keyed-baselines\1max/'
    mkdir -p baselines
    printf 'a.ts: x\nb.ts: y\nc.ts: z\n' > baselines/other.txt
}
wk_case WK78 "a renamed row brings its list in a new file without a tag" 0 '^keyed-baselines +down +0 +3 +\+3 +new row' wk_renamed_row

ROOT="$WK_SAVED_ROOT"
