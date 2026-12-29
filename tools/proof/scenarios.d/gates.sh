# Scenarios for the delivery gates: script-lint.sh (SL), release-gate.sh (RL), artifact-scan.sh (AS), alert-failure.sh (AF) and
# ci/release-build.sh (RB). Sourced by ../proof.sh with its helpers in scope (check, edit, KIT, ROOT, SHELL_BIN). Own folders under
# "$ROOT/gt". The linters, gh and curl are stubs that print what the real tools document; where shellcheck and actionlint are
# installed, SL90 and on run the real ones.

GT="$ROOT/gt"
mkdir -p "$GT"

# gt_skip <id> <scenario> <reason>: a scenario whose tool is not on this machine is counted as skipped.
gt_skip() {
    proof_mine "$1" || return 0
    SKIPPED=$((SKIPPED + 1))
    printf '%s | %s | %s | %s | %s\n' "$1" "$2" "-" "skipped: needs $3" "skipped" >> "$TABLE"
}

# ---------------------------------------------------------------- script-lint.sh
SL="$GT/lint"
git init -q -b main "$SL"
mkdir -p "$SL/scripts" "$SL/.github/workflows" "$GT/lint-bin"
cp "$KIT/tools/script-lint.sh" "$KIT/tools/keyed-baseline.sh" "$SL/scripts/"
printf 'echo $1\n' > "$SL/scripts/a.sh"
printf 'on: push\n' > "$SL/.github/workflows/ci.yml"
(cd "$SL" && git add -A && git commit -q -m base) > /dev/null 2>&1
# The stubs print the files they were given in the two documented formats: what to report is in SL_SHELL and SL_FLOW.
cat > "$GT/lint-bin/shellcheck" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" > "$SL_ARGS"
[ -z "${SL_SHELL:-}" ] || printf '%b\n' "$SL_SHELL"
exit "${SL_SHELL_EXIT:-0}"
STUB
cat > "$GT/lint-bin/actionlint" <<'STUB'
#!/bin/sh
[ -z "${SL_FLOW:-}" ] || printf '%b\n' "$SL_FLOW"
exit "${SL_FLOW_EXIT:-0}"
STUB
chmod +x "$GT/lint-bin/shellcheck" "$GT/lint-bin/actionlint"
# sl <env assignments...> -- <arguments of script-lint.sh>
sl() {
    local set=()
    while [ "$1" != "--" ]; do
        set+=("$1")
        shift
    done
    shift
    (cd "$SL" && env SL_ARGS="$GT/lint-args" PATH="$GT/lint-bin:$PATH" ${set[@]+"${set[@]}"} "$SHELL_BIN" scripts/script-lint.sh "$@")
}
SL_ONE='SL_SHELL=scripts/a.sh:1:6: note: Double quote to prevent globbing and word splitting. [SC2086]'
SL_MOVED='SL_SHELL=scripts/a.sh:9:2: note: Double quote to prevent globbing and word splitting. [SC2086]'
SL_TWICE="$SL_ONE"'\nscripts/a.sh:4:6: note: Double quote to prevent globbing and word splitting. [SC2086]'
SL_RUN='SL_FLOW=.github/workflows/ci.yml:7:9: shellcheck reported issue in this script: SC2086:info:1:6: Double quote [shellcheck]'
SL_RUN_MOVED='SL_FLOW=.github/workflows/ci.yml:20:9: shellcheck reported issue in this script: SC2086:info:3:6: Double quote [shellcheck]'

check SL01 "script-lint: clean tools and no baseline pass" 0 '1 shell file\(s\) and 1 workflow file\(s\)|0 findings' sl --
check SL02 "script-lint: a finding the baseline lacks fails" fail 'findings that are not in baselines/script-lint\.txt' sl "$SL_ONE" SL_SHELL_EXIT=1 --
check SL03 "script-lint: --write refuses to add a finding" fail 'would add findings' sl "$SL_ONE" SL_SHELL_EXIT=1 -- --write
check SL04 "script-lint: --init writes the first baseline" 0 'rewritten, 2 lines' sl "$SL_ONE" SL_SHELL_EXIT=1 "$SL_RUN" SL_FLOW_EXIT=1 -- --init
check SL05 "script-lint: the baseline holds no line number, of the file or inside a run: block" 0 '^0$' "$SHELL_BIN" -c "grep -c -E ':[0-9]+:' '$SL/baselines/script-lint.txt'; true"
check SL06 "script-lint: a finding that moved is still the same finding" 0 '2 findings, the same as' sl "$SL_MOVED" SL_SHELL_EXIT=1 "$SL_RUN_MOVED" SL_FLOW_EXIT=1 --
check SL07 "script-lint: a second finding of the same kind in the same file is new" fail 'findings that are not in' sl "$SL_TWICE" SL_SHELL_EXIT=1 "$SL_RUN" SL_FLOW_EXIT=1 --
check SL08 "script-lint: a fixed finding left in the baseline fails" fail 'no longer found' sl "$SL_ONE" SL_SHELL_EXIT=1 --
check SL09 "script-lint: --write drops the fixed line" 0 'rewritten, 1 lines' sl "$SL_ONE" SL_SHELL_EXIT=1 -- --write
check SL10 "script-lint: shellcheck that could not process a file (exit 2) fails, findings or not" fail 'shellcheck stopped with exit 2' sl "$SL_ONE" SL_SHELL_EXIT=2 --
check SL11 "script-lint: exit 1 without a finding fails" fail 'shellcheck failed without a finding' sl SL_SHELL_EXIT=1 --
check SL12 "script-lint: output that is no finding fails, also with exit 0" fail 'printed lines that are no findings' sl 'SL_SHELL=something went wrong' --
check SL13 "script-lint: actionlint's fatal exit fails" fail 'actionlint stopped with exit 3' sl "$SL_ONE" SL_SHELL_EXIT=1 SL_FLOW_EXIT=3 --
check SL14 "script-lint: no file to lint fails" fail 'so nothing was linted' "$SHELL_BIN" -c "cd '$SL' && sed 's/^SHELL_FILES=.*/SHELL_FILES=\"*.none\"/' scripts/script-lint.sh > scripts/none.sh.tmp && cp '$KIT/tools/keyed-baseline.sh' scripts/ && PATH='$GT/lint-bin':\"\$PATH\" SL_ARGS='$GT/lint-args' bash scripts/none.sh.tmp"
check SL15 "script-lint: a workflow folder without workflows fails" fail 'no workflow file in elsewhere' "$SHELL_BIN" -c "cd '$SL' && sed 's|^WORKFLOW_DIR=.*|WORKFLOW_DIR=\"elsewhere\"|' scripts/script-lint.sh > scripts/dir.sh.tmp && PATH='$GT/lint-bin':\"\$PATH\" SL_ARGS='$GT/lint-args' bash scripts/dir.sh.tmp"
mkdir -p "$GT/nolint"
for tool in bash git dirname mktemp rm cat awk sed; do ln -sf "$(command -v "$tool")" "$GT/nolint/$tool"; done
ln -sf "$SHIM/bash" "$GT/nolint/bash"
check SL16 "script-lint: without shellcheck it fails and does not pass" fail 'shellcheck is not installed' "$SHELL_BIN" -c "cd '$SL' && PATH='$GT/nolint' bash scripts/script-lint.sh"
ln -sf "$GT/lint-bin/shellcheck" "$GT/nolint/shellcheck"
check SL17 "script-lint: without actionlint it fails when there are workflows" fail 'actionlint is not installed' "$SHELL_BIN" -c "cd '$SL' && SL_ARGS='$GT/lint-args' PATH='$GT/nolint' bash scripts/script-lint.sh"
sl -- > /dev/null 2>&1
check SL18 "script-lint: a .shellcheckrc cannot switch a rule off (--norc)" 0 '^\-\-norc --format=gcc --severity=style scripts/a\.sh' cat "$GT/lint-args"
if command -v shellcheck > /dev/null 2>&1 && command -v actionlint > /dev/null 2>&1; then
    SLR="$GT/real-lint"
    git init -q -b main "$SLR"
    mkdir -p "$SLR/scripts" "$SLR/.github/workflows"
    cp "$KIT/tools/script-lint.sh" "$KIT/tools/keyed-baseline.sh" "$SLR/scripts/"
    printf '#!/usr/bin/env bash\necho $1\n' > "$SLR/scripts/a.sh"
    printf 'on: push\njobs:\n  a:\n    runs-on: ubuntu-24.04\n    steps:\n      - run: echo $1\n' > "$SLR/.github/workflows/ci.yml"
    (cd "$SLR" && git add scripts/a.sh .github && git commit -q -m base) > /dev/null 2>&1
    sed 's/^SHELL_FILES=.*/SHELL_FILES="scripts\/a.sh"/' "$KIT/tools/script-lint.sh" > "$SLR/scripts/script-lint.sh"
    check SL90 "script-lint with the real tools: the findings of both make the first baseline" 0 'rewritten, 2 lines' "$SHELL_BIN" -c "cd '$SLR' && bash scripts/script-lint.sh --init"
    check SL91 "script-lint with the real tools: the second run equals the baseline" 0 '2 findings, the same as' "$SHELL_BIN" -c "cd '$SLR' && bash scripts/script-lint.sh"
else
    gt_skip SL90 "script-lint with the real tools: the first baseline" "shellcheck and actionlint"
    gt_skip SL91 "script-lint with the real tools: the second run" "shellcheck and actionlint"
fi

# ---------------------------------------------------------------- release-gate.sh
RL="$GT/gate"
mkdir -p "$RL/scripts" "$RL/bin"
cp "$KIT/tools/release-gate.sh" "$RL/scripts/"
edit "$RL/scripts/release-gate.sh" 's/^    "Kit checks::checks-result.*$/    "Kit checks::checks-result|smoke"/'
RL_SHA=1111111111111111111111111111111111111111
RL_HEAD=2222222222222222222222222222222222222222
# The stub serves one file per kind of request from $RL_DATA; a missing file is a failed read.
cat > "$RL/bin/gh" <<'STUB'
#!/bin/sh
for last; do :; done
case "$last" in
    */pulls*) file=pulls ;;
    */jobs*) file=jobs ;;
    *actions/runs\?*) file=runs ;;
esac
[ -f "$RL_DATA/$file.json" ] || { echo "HTTP 404" >&2; exit 1; }
cat "$RL_DATA/$file.json"
STUB
chmod +x "$RL/bin/gh"
# rl_data <name> <merged PR? yes|no> <run status> <run conclusion> <checks-result> <smoke>
rl_data() {
    local dir="$RL/$1" merged='"2026-01-01T00:00:00Z"'
    mkdir -p "$dir"
    [ "$2" = yes ] || merged=null
    printf '[{"number":7,"merged_at":%s,"merge_commit_sha":"%s","base":{"ref":"main"},"head":{"sha":"%s"}}]\n' "$merged" "$RL_SHA" "$RL_HEAD" > "$dir/pulls.json"
    printf '{"total_count":1,"workflow_runs":[{"id":10,"workflow_id":1,"run_number":1,"event":"pull_request","head_sha":"%s","status":"%s","conclusion":"%s","name":"Kit checks"}]}\n' "$RL_HEAD" "$3" "$4" > "$dir/runs.json"
    printf '{"total_count":2,"jobs":[{"name":"checks-result","conclusion":"%s"},{"name":"smoke","conclusion":"%s"}]}\n' "$5" "$6" > "$dir/jobs.json"
}
rl_data green yes completed success success success
rl_data direct no completed success success success
rl_data red yes completed failure failure success
rl_data running yes in_progress null success success
rl_data skipjob yes completed success success skipped
rl_data skiprun yes completed skipped success success
rl_data nojobs yes completed success success success
printf '{"total_count":2,"jobs":[{"name":"checks-result","conclusion":"success"}]}\n' > "$RL/nojobs/jobs.json"
rl_data other yes completed success success success
printf '{"total_count":1,"workflow_runs":[{"id":10,"workflow_id":1,"run_number":1,"event":"pull_request","head_sha":"%s","status":"completed","conclusion":"success","name":"Docs"}]}\n' "$RL_HEAD" > "$RL/other/runs.json"
rl_data extra yes completed success success success
printf '{"total_count":2,"workflow_runs":[{"id":10,"workflow_id":1,"run_number":1,"event":"pull_request","head_sha":"%s","status":"completed","conclusion":"success","name":"Kit checks"},{"id":11,"workflow_id":2,"run_number":1,"event":"pull_request","head_sha":"%s","status":"completed","conclusion":"cancelled","name":"Extra"}]}\n' "$RL_HEAD" "$RL_HEAD" > "$RL/extra/runs.json"
rl_data older yes completed success success success
printf '{"total_count":2,"workflow_runs":[{"id":9,"workflow_id":1,"run_number":1,"event":"pull_request","head_sha":"%s","status":"completed","conclusion":"cancelled","name":"Kit checks"},{"id":10,"workflow_id":1,"run_number":2,"event":"pull_request","head_sha":"%s","status":"completed","conclusion":"success","name":"Kit checks"}]}\n' "$RL_HEAD" "$RL_HEAD" > "$RL/older/runs.json"
rl_data pushonly yes completed success success success
edit "$RL/pushonly/runs.json" 's/"pull_request"/"push"/'
rl_data short yes completed success success success
edit "$RL/short/runs.json" 's/"total_count":1/"total_count":150/'
rl_data noruns yes completed success success success
command rm -f "$RL/noruns/runs.json"
rl_data junk yes completed success success success
echo '{"message":"Bad credentials"}' > "$RL/junk/pulls.json"
rl_data empty yes completed success success success
: > "$RL/empty/pulls.json"
rl_data wrongbase yes completed success success success
edit "$RL/wrongbase/pulls.json" 's/"ref":"main"/"ref":"other"/'
# rl <data> [script]
rl() { env -u GITHUB_SHA -u GITHUB_OUTPUT RL_DATA="$RL/$1" GITHUB_REPOSITORY=example/app PATH="$RL/bin:$PATH" "$SHELL_BIN" "$RL/scripts/${2:-release-gate.sh}" "$RL_SHA"; }

check RL01 "release-gate: a merged pull request with every required workflow and job green passes" 0 'was green; 1111' rl green
check RL02 "release-gate: a direct push is refused" fail 'no merged pull request into main' rl direct
check RL03 "release-gate: a pull request into another branch does not explain the commit" fail 'no merged pull request into main' rl wrongbase
sed 's/^ALLOW_DIRECT_PUSH="no"$/ALLOW_DIRECT_PUSH="yes"/' "$RL/scripts/release-gate.sh" > "$RL/scripts/allow.sh"
check RL04 "release-gate: a direct push passes only when configured, and says it is not verified" 0 'NOT VERIFIED' rl direct allow.sh
check RL05 "release-gate: it writes verified=direct-push for the pipeline" 0 '^verified=direct-push$' "$SHELL_BIN" -c "cd '$RL' && env GITHUB_OUTPUT='$RL/out' RL_DATA='$RL/direct' GITHUB_REPOSITORY=example/app PATH='$RL/bin':\"\$PATH\" bash scripts/allow.sh $RL_SHA > /dev/null && cat '$RL/out'"
check RL06 "release-gate: a failed run is refused" fail 'concluded failure' rl red
check RL07 "release-gate: a run still in progress is refused" fail 'is in_progress' rl running
check RL08 "release-gate: a skipped required job is not green" fail 'required job "smoke" of "Kit checks" is skipped' rl skipjob
check RL09 "release-gate: a skipped required workflow is not green" fail 'concluded skipped|conclusion skipped, not success' rl skiprun
check RL10 "release-gate: a required job that does not exist is not green" fail 'required job "smoke" of "Kit checks" is missing' rl nojobs
check RL11 "release-gate: another green workflow does not stand in for a required one" fail 'required workflow "Kit checks" did not run' rl other
check RL12 "release-gate: a cancelled workflow that is not required still refuses" fail 'workflow "Extra" \(run 11\) concluded cancelled' rl extra
check RL13 "release-gate: an older cancelled run that a newer green one replaced does not count" 0 'was green' rl older
check RL14 "release-gate: a push run on the head is no pull request run" fail 'no pull_request run exists' rl pushonly
check RL15 "release-gate: an incomplete list of runs refuses" fail 'incomplete \(1 of 150\)' rl short
check RL16 "release-gate: a read that fails refuses" fail 'cannot read repos/example/app/actions/runs' rl noruns
check RL17 "release-gate: an error object instead of a list refuses" fail 'unexpected shape' rl junk
check RL18 "release-gate: an empty answer refuses" fail 'empty or not JSON' rl empty
check RL19 "release-gate: a short sha is refused" fail 'not a full commit sha' "$SHELL_BIN" -c "cd '$RL' && GITHUB_REPOSITORY=example/app PATH='$RL/bin':\"\$PATH\" bash scripts/release-gate.sh abc123"
sed 's/^ALLOW_DIRECT_PUSH="no"$/ALLOW_DIRECT_PUSH="maybe"/' "$RL/scripts/release-gate.sh" > "$RL/scripts/maybe.sh"
check RL20 "release-gate: a setting that is neither yes nor no refuses" fail 'not yes or no' rl green maybe.sh

# ---------------------------------------------------------------- artifact-scan.sh
AS="$GT/scan"
mkdir -p "$AS/scripts" "$AS/tree/public/build" "$AS/tree/vendor/composer/ca-bundle/res"
cp "$KIT/tools/artifact-scan.sh" "$AS/scripts/"
check AS01 "artifact-scan: with its placeholder left in REQUIRED it refuses" fail 'still holds its placeholder' "$SHELL_BIN" "$AS/scripts/artifact-scan.sh" "$AS/tree"
edit "$AS/scripts/artifact-scan.sh" 's|^    "<path that must be in the artifact.*$|    "public/build/manifest.json"|'
echo '{}' > "$AS/tree/public/build/manifest.json"
echo 'certificates' > "$AS/tree/vendor/composer/ca-bundle/res/cacert.pem"
echo 'const template = "//# sourceMappingURL=data:application/json;base64," + map;' > "$AS/tree/public/build/app.js"
as() { "$SHELL_BIN" "$AS/scripts/artifact-scan.sh" "$@"; }
check AS02 "artifact-scan: a clean folder passes; the certificate bundle is allowed and a tool's template string is no source map" 0 '3 files in .*, clean' as "$AS/tree"
(cd "$AS/tree" && tar -czf ../clean.tar.gz .)
check AS03 "artifact-scan: the same as an archive" 0 '3 files in .*clean\.tar\.gz, clean' as "$AS/clean.tar.gz"
check AS04 "artifact-scan --self-test: every rule rejects its planted file" 0 'planted violations, all rejected' as --self-test
# A rule that stopped matching: the self-test must notice, because it calls the real scan.
sed 's/^    "environment file::.*$/    "environment file::(^|\/)\\.envv$::.env"/' "$AS/scripts/artifact-scan.sh" > "$AS/scripts/broken.sh"
check AS05 "artifact-scan --self-test: a path rule that no longer matches fails the self-test" fail 'the forbidden file \.env was not rejected' "$SHELL_BIN" "$AS/scripts/broken.sh" --self-test
sed 's/(AKIA|ASIA)\[0-9A-Z\]{16}/(AKIA|ASIA)[0-9]{99}/' "$AS/scripts/artifact-scan.sh" > "$AS/scripts/broken2.sh"
check AS06 "artifact-scan --self-test: a secret rule that no longer matches fails the self-test" fail 'planted secret \(cloud access key\) was not rejected' "$SHELL_BIN" "$AS/scripts/broken2.sh" --self-test
awk '/^for rule in "\$\{SECRETS\[@\]\}"; do$/ { n++; if (n == 1) { print "for rule in; do"; next } } { print }' "$AS/scripts/artifact-scan.sh" > "$AS/scripts/broken3.sh"
check AS07 "artifact-scan --self-test: a scan that no longer searches for secrets fails the self-test" fail 'planted secret \(private key\) was not rejected' "$SHELL_BIN" "$AS/scripts/broken3.sh" --self-test
# as_planted <name> <path> <content>: a copy of the clean folder with one file more.
as_planted() {
    cp -R "$AS/tree" "$AS/$1"
    mkdir -p "$AS/$1/$(dirname "$2")"
    printf '%s\n' "$3" > "$AS/$1/$2"
}
AS_FAKE="AKIA""0000000000000000"
as_planted secret config/app.php "\$key = '$AS_FAKE';"
check AS08 "artifact-scan: a secret is reported by file and rule" fail 'secret \(cloud access key\): config/app\.php' as "$AS/secret"
check AS09 "artifact-scan: the secret itself is never printed" 0 '^0$' "$SHELL_BIN" -c "bash '$AS/scripts/artifact-scan.sh' '$AS/secret' 2>&1 | grep -c '$AS_FAKE'; true"
printf 'binary\000%s\n' "$AS_FAKE" > "$AS/secret/config/app.php"
check AS10 "artifact-scan: a secret in a file with binary bytes is found" fail 'secret \(cloud access key\)' as "$AS/secret"
as_planted envfile .env.production "A=1"
check AS11 "artifact-scan: an environment file fails" fail 'forbidden \(environment file\): \.env\.production' as "$AS/envfile"
as_planted pem storage.pem "x"
check AS12 "artifact-scan: a .pem outside the allowed bundle fails" fail 'forbidden \(key file\): storage\.pem' as "$AS/pem"
cp -R "$AS/tree" "$AS/linked" && ln -s /etc/hosts "$AS/linked/hosts"
check AS13 "artifact-scan: a symbolic link fails" fail 'not a plain file or folder: hosts' as "$AS/linked"
mkdir -p "$AS/hollow"
check AS14 "artifact-scan: a folder without files fails" fail 'holds no file' as "$AS/hollow"
echo "not an archive" > "$AS/junk.tar.gz"
check AS15 "artifact-scan: a file that is no archive fails" fail 'cannot list the archive' as "$AS/junk.tar.gz"
check AS16 "artifact-scan: a missing archive fails" fail 'cannot read' as "$AS/none.tar.gz"
# -P keeps the ".." in the member name, in GNU tar and in bsdtar.
(cd "$AS/tree" && tar -P -cf ../escape.tar ../clean.tar.gz)
check AS17 "artifact-scan: an entry with .. is refused before anything is unpacked" fail 'absolute path or a "\.\."' as "$AS/escape.tar"
for f in prod acceptance; do
    as_planted "env-$f" ".env.$f" "A=1"
    check "AS19-$f" "artifact-scan: .env.$f fails" fail "forbidden \\(environment file\\): \\.env\\.$f" as "$AS/env-$f"
done
as_planted env-dev config/.env.dev "A=1"
check AS20 "artifact-scan: an environment file in a folder fails" fail 'forbidden \(environment file\): config/\.env\.dev' as "$AS/env-dev"
as_planted env-example .env.example "A="
check AS21 "artifact-scan: .env.example passes" 0 'clean' as "$AS/env-example"
as_planted crlf-key config/key.json '{"k":"-----BEGIN PRIVATE'' KEY-----\r\nMIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcwggSjAgEAAoIBAQ"}'
check AS22 "artifact-scan: a private key with literal \\r\\n in a JSON string is found" fail 'secret \(private key in a string with CRLF\): config/key\.json' as "$AS/crlf-key"
command rm "$AS/tree/public/build/manifest.json"
check AS18 "artifact-scan: a missing required file fails" fail 'missing required file: public/build/manifest\.json' as "$AS/tree"

# ---------------------------------------------------------------- alert-failure.sh
AF="$GT/alert"
mkdir -p "$AF/bin"
cat > "$AF/bin/gh" <<'STUB'
#!/bin/sh
path=""
post=0
for argument; do
    case "$argument" in
        repos/*) path="$argument" ;;
        -f) post=1 ;;
    esac
done
if [ "$post" -eq 1 ]; then
    printf '%s\n' "$*" >> "$AF_SENT"
    exit "${AF_POST_EXIT:-0}"
fi
case "$path" in
    */workflows/*) [ -n "${AF_RUNS:-}" ] || exit 1; printf '%s' "$AF_RUNS" ;;
    */issues*) printf '%s' "${AF_ISSUES:-[]}" ;;
esac
STUB
cat > "$AF/bin/curl" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >> "$AF_SENT"
exit "${AF_CURL_EXIT:-0}"
STUB
chmod +x "$AF/bin/gh" "$AF/bin/curl"
# af <assignments...>: a failed push on main, then the given values on top
af() {
    : > "$AF/sent"
    env -u ALERT_CHANNEL -u ALERT_WEBHOOK_URL AF_SENT="$AF/sent" PATH="$AF/bin:$PATH" GITHUB_REPOSITORY=example/app ALERT_EVENT=push ALERT_CONCLUSION=failure ALERT_NAME="Kit checks" ALERT_BRANCH=main ALERT_RUN_URL=https://example.test/run ALERT_WORKFLOW_ID=1 ALERT_RUN_NUMBER=5 "$@" "$SHELL_BIN" "$KIT/tools/alert-failure.sh" && cat "$AF/sent"
}
AF_GREEN='{"workflow_runs":[{"run_number":4,"conclusion":"success"},{"run_number":3,"conclusion":"failure"}]}'
AF_RED='{"workflow_runs":[{"run_number":6,"conclusion":"success"},{"run_number":4,"conclusion":"cancelled"},{"run_number":3,"conclusion":"failure"}]}'
check AF01 "alert: a failed scheduled run opens an issue at once" 0 'repos/example/app/issues -f title=Unattended run failing: Kit checks on main' af ALERT_EVENT=schedule
check AF02 "alert: the first failed push does not alert" 0 'the alert comes when the next one fails too' af AF_RUNS="$AF_GREEN"
check AF03 "alert: the second failed push in a row alerts; a cancelled run between them does not reset it, a later green run does not hide the earlier failure" 0 'body=two push runs in a row failed' af AF_RUNS="$AF_RED"
AF_NEWER='{"workflow_runs":[{"run_number":6,"conclusion":"failure"},{"run_number":4,"conclusion":"success"}]}'
check AF03b "alert: of two runs side by side the newer failed first: the older one alerts when it fails too" 0 'body=two push runs in a row failed' af AF_RUNS="$AF_NEWER"
check AF04 "alert: a history that cannot be read alerts" 0 'the run before it was not read' af
check AF05 "alert: a history that is no JSON alerts" 0 'opened an issue' af AF_RUNS="<html>"
check AF06 "alert: an open issue with the title gets a comment, not a second issue" 0 'repos/example/app/issues/42/comments' af ALERT_EVENT=schedule AF_ISSUES='[{"number":41,"title":"Unattended run failing: Kit checks on main","pull_request":{}},{"number":42,"title":"Unattended run failing: Kit checks on main"}]'
check AF07 "alert: a green run says nothing" 0 'nothing to report' af ALERT_CONCLUSION=success
check AF08 "alert: a cancelled push is a replaced push" 0 'not a failure' af ALERT_CONCLUSION=cancelled
check AF09 "alert: a cancelled scheduled run was cut off and alerts" 0 'opened an issue' af ALERT_EVENT=schedule ALERT_CONCLUSION=cancelled
check AF10 "alert: a delivery that fails is a failure" fail 'THE ALERT WAS NOT DELIVERED' af ALERT_EVENT=schedule AF_POST_EXIT=1
check AF11 "alert: the webhook channel posts the text" 0 '"text": "Unattended run failing: Kit checks on main' af ALERT_EVENT=schedule ALERT_CHANNEL=webhook ALERT_WEBHOOK_URL=https://example.test/hook
check AF12 "alert: the webhook channel without its URL fails" fail 'ALERT_WEBHOOK_URL is not set' af ALERT_EVENT=schedule ALERT_CHANNEL=webhook
check AF13 "alert: a webhook that refuses fails" fail 'the webhook refused' af ALERT_EVENT=schedule ALERT_CHANNEL=webhook ALERT_WEBHOOK_URL=https://example.test/hook AF_CURL_EXIT=22
check AF14 "alert: a missing value is a usage error" fail 'ALERT_BRANCH is not set' af ALERT_BRANCH=

# ---------------------------------------------------------------- ci/release-build.sh
RB="$GT/build"
mkdir -p "$RB/scripts"
cp "$KIT/ci/release-build.sh" "$RB/scripts/"
check RB01 "release-build: a placeholder left in a task stops before any task runs" fail 'task "Install" still holds a placeholder' "$SHELL_BIN" -c "cd '$RB' && bash scripts/release-build.sh"
edit "$RB/scripts/release-build.sh" 's/^    "Install::.*$/    "Install::echo installed >> steps"/; s/^    "Build::.*$/    "Build::echo built >> steps"/; s/^    "SSR boots alone::.*$/    "SSR boots alone::echo ssr >> steps"/; s/^    "Bundle budgets::.*$/    "Bundle budgets::false | cat"/; s/^    "Stable chunk names::.*$/    "Stable chunk names::true"/; s/^    "Package::.*$/    "Package::echo \\"$ARTIFACT\\" >> steps"/; s/^    "Scan self-test::.*$/    "Scan self-test::true"/; s/^    "Artifact scan::.*$/    "Artifact scan::true"/'
check RB02 "release-build: a task that fails, also inside a pipe, stops the run and is named" fail 'the task "Bundle budgets" failed' "$SHELL_BIN" -c "cd '$RB' && bash scripts/release-build.sh"
check RB03 "release-build: nothing after the failed task ran" 0 '^installed built ssr $' "$SHELL_BIN" -c "tr '\n' ' ' < '$RB/steps'"
edit "$RB/scripts/release-build.sh" 's/^    "Bundle budgets::.*$/    "Bundle budgets::true"/'
check RB04 "release-build: every task in order, and the artifact name reaches the tasks" 0 'every task passed' "$SHELL_BIN" -c "cd '$RB' && : > steps && bash scripts/release-build.sh && grep -q '^artifact.tar.gz$' steps"

# ---------------------------------------------------------------- doctor.sh and the files above
# A copy of the kit without its history, so the doctor does not search commits for the drifted body.
DG="$GT/doctor"
mkdir -p "$DG/kit" "$DG/p/scripts"
cp -R "$KIT/tools" "$KIT/ci" "$DG/kit/"
git init -q -b main "$DG/p"
for f in ci-ratchets.sh debt-dashboard.sh ci-commit-messages.sh ci-parallel.sh kit-config.sh script-lint.sh release-gate.sh artifact-scan.sh alert-failure.sh ssr-selfcontained.mjs bundle-budget.mjs names-stable.mjs; do cp "$KIT/tools/$f" "$DG/p/scripts/"; done
cp "$KIT/ci/checks.sh" "$KIT/ci/release-build.sh" "$DG/p/scripts/"
dg() { "$SHELL_BIN" "$DG/kit/tools/doctor.sh" --kit "$DG/kit" --project "$DG/p" "$@"; }
check DG01 "doctor: the new scripts of ci/ and tools/ are compared" 0 'names-stable\.mjs +identical' dg
edit "$DG/p/scripts/names-stable.mjs" 's/Stable names:/Stable name:/'
check DG02 "doctor: an edited .mjs tool is reported" fail 'names-stable\.mjs +body-differs' dg
dg --upgrade-plan --apply > "$DG/apply.out" 2>&1
check DG03 "doctor --apply: the .mjs tool gets the kit's body back, parsed by node and not by bash" 0 '^same$' "$SHELL_BIN" -c "cmp '$DG/p/scripts/names-stable.mjs' '$DG/kit/tools/names-stable.mjs' && echo same"
edit "$DG/p/scripts/release-build.sh" 's/^    "Scan self-test::.*$/    "Scan self-test::true"/; s/^    "Artifact scan::.*$/    "Artifact scan::true"/; s/^    "Install::.*$/    "Install::echo installed"/'
check DG05 "doctor: a gate line of release-build.sh replaced with true is reported; a filled placeholder is not part of it" fail 'release-build\.sh +body-differs' dg
dg --upgrade-plan --apply > "$DG/apply-build.out" 2>&1
check DG06 "doctor --apply: the gate lines come back and the filled placeholder stays" 0 '^2 1$' "$SHELL_BIN" -c "echo \"\$(grep -c -E '\"(Scan self-test|Artifact scan)::bash scripts/artifact-scan' '$DG/p/scripts/release-build.sh') \$(grep -c 'Install::echo installed' '$DG/p/scripts/release-build.sh')\""
command rm "$DG/p/scripts/script-lint.sh"
check DG04 "doctor: a missing script-lint.sh is a divergence, checks.sh calls it" fail 'script-lint\.sh +missing' dg

# ---------------------------------------------------------------- the pipeline files
# sk_code <file>: the lines that are no comment.
sk_code() { grep -v -E '^[[:space:]]*#' "$KIT/ci/$1"; }
sk_count() { sk_code "$1" | grep -c -E -e "$2"; true; }
for f in github-actions github-actions-runner; do
    check "SK01-$f" "$f.yml: the two jobs that run the task Script lint install actionlint; the scheduled job installs no linter" 0 '^2$' sk_count "$f.yml" 'name: Install actionlint'
    check "SK02-$f" "$f.yml: a job builds the release on every pull request with scripts/release-build.sh" 0 '^1$' sk_count "$f.yml" 'run: bash scripts/release-build\.sh'
done
check SK03 "gitlab-ci.yml: release build job and alert job" 0 '^2$' sk_count gitlab-ci.yml 'bash scripts/(release-build|alert-failure)\.sh'
check SK04 "gitlab-ci.yml: the two jobs that lint the scripts install the linters; the scheduled job installs none" 0 '^2$' sk_count gitlab-ci.yml '<install .*shellcheck'
check SK05 "bitbucket-pipelines.yml: release build on the pull request and on the deploying branch" 0 '^2$' sk_count bitbucket-pipelines.yml 'bash scripts/release-build\.sh'
check SK06 "bitbucket-pipelines.yml: every step of the deploying branches and the scheduled step report a failure" 0 '^9 9$' "$SHELL_BIN" -c "steps=\$(sed -n '/^  branches:/,\$p' '$KIT/ci/bitbucket-pipelines.yml' | grep -c -E '^ +name: '); echo \"\$steps \$(grep -c -E 'bash scripts/alert-failure\\.sh' '$KIT/ci/bitbucket-pipelines.yml')\""
check SK06b "bitbucket-pipelines.yml: the scheduled step installs no linter" 0 '^0$' "$SHELL_BIN" -c "sed -n '/^  custom:/,\$p' '$KIT/ci/bitbucket-pipelines.yml' | grep -c 'shellcheck'; true"
check SK07 "github-actions-alert.yml: checks out the default branch only, never the ref of the run it reports" 0 '^0$' sk_count github-actions-alert.yml 'ref:|head_sha'
check SK08 "github-actions-alert.yml: no value of the reported run inside a run: line" 0 '^0$' sk_count github-actions-alert.yml 'run:.*github\.event'
check SK09 "github-actions-alert.yml: fires on completed runs and passes what the script reads" 0 '^9$' sk_count github-actions-alert.yml 'types: \[completed\]|ALERT_(EVENT|CONCLUSION|NAME|BRANCH|RUN_URL|WORKFLOW_ID|RUN_NUMBER):|run: bash scripts/alert-failure\.sh'
check SK10 "github-actions-release.yml: the build needs the gate, and a release in flight is never cancelled" 0 '^4$' sk_count github-actions-release.yml 'needs: gate|cancel-in-progress: false|run: bash scripts/(release-gate|release-build)\.sh'
check SK11 "no pipeline file of these names a secrets.* value" 0 '^0 0$' "$SHELL_BIN" -c "for f in github-actions-alert github-actions-release; do grep -v -E '^[[:space:]]*#' '$KIT'/ci/\$f.yml | grep -c 'secrets\\.'; done | tr '\n' ' ' | sed 's/ \$//'"
