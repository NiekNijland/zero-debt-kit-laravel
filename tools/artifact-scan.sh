#!/usr/bin/env bash

# The last check before a release artifact leaves the pipeline: what is packaged, not what the packaging command meant to leave
# out. Copy to scripts/artifact-scan.sh.
#
#   bash scripts/artifact-scan.sh <archive or folder>    fails on a forbidden file, a missing required file, a secret, an inline
#                                                        source map, or an entry that is no plain file or folder
#   bash scripts/artifact-scan.sh --self-test            plants one violation per rule and calls the scan above on each:
#                                                        a rule that no longer fires fails the run
#
# A path is reported with the name of its rule, never the matched text. An archive that cannot be listed or unpacked, a file that
# cannot be read, or an artifact without files, fails.

# >>> config: the project sets every value in this block
# Files the artifact must hold, non-empty, by their path inside it. At least one: an empty artifact must not pass.
REQUIRED=(
    "<path that must be in the artifact, for example public/build/manifest.json>"
)
# "<name>::<extended regular expression on the path inside the artifact>::<a path it must reject, for the self-test>"
FORBIDDEN=(
    "environment file::(^|/)\.env(\.[^/]*)?$::.env"
    "package manager credentials::(^|/)(auth\.json|\.npmrc)$::auth.json"
    "version control::(^|/)\.git/::.git/config"
    "node modules::(^|/)node_modules/::node_modules/package/index.js"
    "application storage::^storage/::storage/logs/app.log"
    "tests::^tests/::tests/ExampleTest.php"
    "source map::\.map$::public/build/assets/app.js.map"
    "key file::\.(pem|key|p12|pfx)$::server.key"
    "SSH key::(^|/)id_(rsa|ecdsa|ed25519)$::.ssh/id_rsa"
)
# Paths the FORBIDDEN rules let through, one extended regular expression each. A public certificate bundle is the usual case.
ALLOWED_PATHS=(
    "(^|/)\.env\.example$"
    "^vendor/composer/ca-bundle/res/cacert\.pem$"
)
# "<name>::<extended regular expression on a line of a file>::<a value it must reject>". In the value every "~" is removed before it
# is planted, so this file holds no string that a secret scan of the repository would report.
SECRETS=(
    "private key::^-----BEGIN ([A-Z]+ )*PRIVATE KEY( BLOCK)?-----[[:space:]]*$::-----BEGIN RSA PRIVATE~ KEY-----"
    "private key in a string::PRIVATE KEY-----(\\\\n)+[A-Za-z0-9+/]{32}::PRIVATE~ KEY-----\nMIIEvQIBADANBgkqhkiG9w0BAQEFAASC"
    "private key in a string with CRLF::PRIVATE KEY-----((\\\\r)?\\\\n)+[A-Za-z0-9+/]{32}::PRIVATE~ KEY-----\r\nMIIEvQIBADANBgkqhkiG9w0BAQEFAASC"
    "cloud access key::(AKIA|ASIA)[0-9A-Z]{16}::AK~IA0000000000000000"
    "GitHub token::(gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9]{22}_)::gh~p_000000000000000000000000000000000000"
    "Slack token::xox[baprs]-[0-9]{10,}-[0-9A-Za-z-]{10,}::xo~xb-0000000000-000000000000"
    "live payment key::(sk|rk)_live_[0-9A-Za-z]{24,}::sk_~live_000000000000000000000000"
    "API secret key::sk-(ant|proj)-[A-Za-z0-9_-]{32,}::sk-~ant-00000000000000000000000000000000"
    "application key::APP_KEY=base64:[A-Za-z0-9+/]{43}=::APP_KEY=base64~:0000000000000000000000000000000000000000000="
)
# Paths whose content is not searched for secrets, one extended regular expression each (a documented example key in a package).
SECRET_ALLOWED_PATHS=()
# <<< config

set -euo pipefail
export LC_ALL=C

usage() {
    echo "Usage: bash scripts/artifact-scan.sh <archive or folder> | --self-test" >&2
    exit 64
}
[ "$#" -eq 1 ] || usage

fail() {
    echo "Artifact scan: $1. FAILS" >&2
    exit 1
}

[ "${#REQUIRED[@]}" -gt 0 ] || fail "REQUIRED is empty: name the files the artifact must hold"
for path in "${REQUIRED[@]}"; do
    case "$path" in
        "<"*) fail "REQUIRED still holds its placeholder: name the files the artifact must hold" ;;
    esac
done
[ "${#FORBIDDEN[@]}" -gt 0 ] || fail "FORBIDDEN is empty"
[ "${#SECRETS[@]}" -gt 0 ] || fail "SECRETS is empty"

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# A source map written into the file itself. The pattern asks for data after the comma, so a tool's own template string does not match.
INLINE_MAP="[#@] sourceMappingURL=data:application/json[^,'\"]*,[A-Za-z0-9+/%{]{16}"

self_test() {
    local rule name rest sample path tree="" failed=0 cases=0 number=0 out status

    # build [<path to leave out>]: a new tree that holds the required files, in its own folder, so no case sees another's plants.
    build() {
        local required
        number=$((number + 1))
        tree="$WORK/case$number"
        mkdir -p "$tree"
        for required in "${REQUIRED[@]}"; do
            [ "$required" != "${1:-}" ] || continue
            mkdir -p "$tree/$(dirname "$required")"
            echo "content" > "$tree/$required"
        done
    }
    # plant <path> <line>
    plant() {
        mkdir -p "$tree/$(dirname "$1")"
        printf '%s\n' "$2" > "$tree/$1"
    }
    # expect <what> <text the scan must print> <target>
    expect() {
        cases=$((cases + 1))
        status=0
        out=$(bash "$SELF" "$3" 2>&1) || status=$?
        if [ "$status" -ne 1 ] || ! grep -q -F -e "$2" <<< "$out"; then
            echo "Artifact scan self-test: $1 was not rejected (exit $status)" >&2
            printf '%s\n' "$out" >&2
            failed=$((failed + 1))
        fi
    }

    build
    status=0
    out=$(bash "$SELF" "$tree" 2>&1) || status=$?
    [ "$status" -eq 0 ] || {
        printf '%s\n' "$out" >&2
        fail "self-test: a tree that holds only the required files is rejected"
    }

    for rule in "${FORBIDDEN[@]}"; do
        name="${rule%%::*}"
        sample="${rule##*::}"
        build
        plant "$sample" "planted"
        expect "the forbidden file $sample" "forbidden ($name): $sample" "$tree"
    done
    for rule in "${SECRETS[@]}"; do
        name="${rule%%::*}"
        rest="${rule#*::}"
        sample="${rest##*::}"
        build
        plant planted.txt "${sample//\~/}"
        expect "a planted secret ($name)" "secret ($name): planted.txt" "$tree"
    done
    build
    plant planted.js "//# sourceMappingURL=data:application/json;base64,eyJ2ZXJzaW9uIjozfQ=="
    expect "an inline source map" "inline source map: planted.js" "$tree"
    build "${REQUIRED[0]}"
    plant planted.txt "planted"
    expect "a missing required file" "missing required file: ${REQUIRED[0]}" "$tree"
    build
    ln -s /etc/hosts "$tree/link"
    expect "a symbolic link" "not a plain file or folder: link" "$tree"
    build
    plant .env "planted"
    tar -czf "$WORK/planted.tar.gz" -C "$tree" .
    expect "a forbidden file inside an archive" ": .env" "$WORK/planted.tar.gz"

    [ "$failed" -eq 0 ] || fail "self-test: $failed of $cases planted violations passed the scan"
    echo "Artifact scan self-test: $cases planted violations, all rejected."
}

if [ "$1" = "--self-test" ]; then
    self_test
    exit 0
fi
case "$1" in
    -*) usage ;;
esac

TARGET="$1"
PROBLEMS=0
problem() {
    echo "Artifact scan: $1" >&2
    PROBLEMS=$((PROBLEMS + 1))
}

if [ -d "$TARGET" ]; then
    DIR=$(cd "$TARGET" && pwd)
else
    [ -f "$TARGET" ] && [ -r "$TARGET" ] || fail "cannot read $TARGET"
    tar -tf "$TARGET" > "$WORK/names" 2> "$WORK/err" || fail "cannot list the archive $TARGET: $(head -n 1 "$WORK/err")"
    # An entry that would be written outside the folder is refused before anything is unpacked.
    if grep -q -E '^/|(^|/)\.\.(/|$)' "$WORK/names"; then
        fail "the archive holds an absolute path or a \"..\": $(grep -m1 -E '^/|(^|/)\.\.(/|$)' "$WORK/names")"
    fi
    DIR="$WORK/content"
    mkdir "$DIR"
    tar -xf "$TARGET" -C "$DIR" 2> "$WORK/err" || fail "cannot unpack $TARGET: $(head -n 1 "$WORK/err")"
fi

cd "$DIR"
find . ! -type f ! -type d > "$WORK/special" || fail "cannot read every folder of $TARGET"
while IFS= read -r path; do
    problem "not a plain file or folder: ${path#./}"
done < "$WORK/special"
find . -type f > "$WORK/found" || fail "cannot read every folder of $TARGET"
sed 's|^\./||' "$WORK/found" > "$WORK/files"
[ -s "$WORK/files" ] || fail "$TARGET holds no file"

# drop_allowed <expression...>: the paths on standard input that match none of the expressions.
drop_allowed() {
    local expression args=()
    for expression in "$@"; do
        args+=(-e "$expression")
    done
    if [ "${#args[@]}" -eq 0 ]; then
        cat
        return 0
    fi
    grep -v -E "${args[@]}" || [ $? -eq 1 ]
}

# matching <file of results> <grep arguments...>: grep where "no match" is a result and every other error stops the run.
matching() {
    local out="$1" status=0
    shift
    grep "$@" > "$out" 2> "$WORK/err" || status=$?
    [ "$status" -le 1 ] || fail "grep failed (exit $status): $(head -n 1 "$WORK/err")"
}

for path in "${REQUIRED[@]}"; do
    [ -f "$path" ] && [ -s "$path" ] || problem "missing required file: $path"
done

for rule in "${FORBIDDEN[@]}"; do
    name="${rule%%::*}"
    rest="${rule#*::}"
    matching "$WORK/hits" -E -e "${rest%::*}" "$WORK/files"
    drop_allowed ${ALLOWED_PATHS[@]+"${ALLOWED_PATHS[@]}"} < "$WORK/hits" > "$WORK/kept"
    while IFS= read -r path; do
        problem "forbidden ($name): $path"
    done < "$WORK/kept"
done

for rule in "${SECRETS[@]}"; do
    name="${rule%%::*}"
    rest="${rule#*::}"
    matching "$WORK/hits" -r -a -l -E -e "${rest%::*}" .
    sed 's|^\./||' "$WORK/hits" | drop_allowed ${SECRET_ALLOWED_PATHS[@]+"${SECRET_ALLOWED_PATHS[@]}"} > "$WORK/kept"
    while IFS= read -r path; do
        problem "secret ($name): $path"
    done < "$WORK/kept"
done

matching "$WORK/hits" -r -a -l -E --include='*.js' --include='*.mjs' --include='*.cjs' --include='*.css' -e "$INLINE_MAP" .
while IFS= read -r path; do
    problem "inline source map: ${path#./}"
done < "$WORK/hits"

[ "$PROBLEMS" -eq 0 ] || fail "$PROBLEMS problem(s) in $TARGET"
echo "Artifact scan: $(wc -l < "$WORK/files" | tr -d ' ') files in $TARGET, clean."
