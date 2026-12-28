# Scenarios WK*: the ratchet script's own defects. Sourced by ../proof.sh with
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

ROOT="$WK_SAVED_ROOT"
