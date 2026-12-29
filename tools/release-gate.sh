#!/usr/bin/env bash

# Single quotes hold literal text on purpose.
# shellcheck disable=SC2016

# The release gate for a host that cannot require checks (a GitHub private repository on a free plan): refuse to release a commit
# whose pull request was not green. Copy to scripts/release-gate.sh and run it first in the release pipeline.
#
#   bash scripts/release-gate.sh [<full commit sha>]        default: GITHUB_SHA, then HEAD
#
# Needs gh (with GH_TOKEN or GITHUB_TOKEN: contents, pull-requests and actions read), jq, and GITHUB_REPOSITORY or
# RELEASE_GATE_REPO ("owner/name"). It passes only when all of this is read and true:
#   - a merged pull request into RELEASE_BRANCH has this commit as its merge commit (merge, squash or rebase);
#   - on the head of that pull request, every workflow of REQUIRED_WORKFLOWS ran for the pull_request event, and its latest run
#     and every job named for it concluded "success". Skipped is not success;
#   - no other pull_request workflow on that head is failing, cancelled or still running.
# Anything that cannot be read refuses, and so does a commit pushed directly (see ALLOW_DIRECT_PUSH). With GITHUB_OUTPUT set it
# writes verified=pull-request or verified=direct-push, so the pipeline can run its own checks for a direct push.
# It judges the pull request's runs. It does not test the merge result: a release pipeline still runs its tests where the base
# branch can have moved between the last run and the merge.

# >>> config: the project sets every value in this block
# One entry per workflow that must be green, by its name: "<workflow name>::<job>|<job>". Name every job that must have run and
# succeeded (a matrix job by the job that collects it). An entry without "::" asks only for the conclusion of the workflow's run,
# which is "success" also when some of its jobs were skipped.
REQUIRED_WORKFLOWS=(
    "Kit checks::checks-result|backend-tests|frontend-tests|smoke|release-build"
)
# The branch that releases.
RELEASE_BRANCH="main"
# "yes" lets a commit that no merged pull request explains pass. Then nothing has checked it: the release pipeline must run every
# check itself for verified=direct-push.
ALLOW_DIRECT_PUSH="no"
# <<< config

set -euo pipefail

refuse() {
    echo "Release gate: $1. REFUSED" >&2
    exit 1
}

[ "$#" -le 1 ] || {
    echo "Usage: bash scripts/release-gate.sh [<full commit sha>]" >&2
    exit 64
}
command -v gh > /dev/null 2>&1 || refuse "gh is not installed, so nothing can be read"
command -v jq > /dev/null 2>&1 || refuse "jq is not installed, so nothing can be read"
[ "${#REQUIRED_WORKFLOWS[@]}" -gt 0 ] || refuse "REQUIRED_WORKFLOWS is empty, so nothing is required"
case "$ALLOW_DIRECT_PUSH" in
    yes | no) ;;
    *) refuse "ALLOW_DIRECT_PUSH is \"$ALLOW_DIRECT_PUSH\", not yes or no" ;;
esac

SHA="${1:-${GITHUB_SHA:-}}"
[ -n "$SHA" ] || SHA=$(git rev-parse HEAD 2> /dev/null) || refuse "no commit given and HEAD cannot be read"
[[ "$SHA" =~ ^[0-9a-f]{40}$ ]] || refuse "\"$SHA\" is not a full commit sha"
REPO="${RELEASE_GATE_REPO:-${GITHUB_REPOSITORY:-}}"
[[ "$REPO" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || refuse "set GITHUB_REPOSITORY or RELEASE_GATE_REPO to owner/name"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# api <file> <path>: every page of one API read into <file>, as one JSON array of the pages.
api() {
    gh api --paginate "$2" > "$WORK/raw" 2> "$WORK/err" || {
        cat "$WORK/err" >&2
        refuse "cannot read $2"
    }
    jq -s -e 'length > 0' "$WORK/raw" > /dev/null 2>&1 || refuse "the answer of $2 is empty or not JSON"
    jq -s . "$WORK/raw" > "$1"
}

# query <file> <jq arguments...>: a failed query (an answer of another shape, such as an error object) refuses. Call it in an
# assignment or with a redirect, never inside another substitution, so its exit reaches the script.
query() {
    local file="$1"
    shift
    jq -r "$@" "$file" 2> "$WORK/err" || refuse "the API answered in an unexpected shape ($(head -n 1 "$WORK/err"))"
}

verified() {
    [ -z "${GITHUB_OUTPUT:-}" ] || echo "verified=$1" >> "$GITHUB_OUTPUT"
}

api "$WORK/pulls" "repos/$REPO/commits/$SHA/pulls?per_page=100"
PULL=$(query "$WORK/pulls" --arg sha "$SHA" --arg base "$RELEASE_BRANCH" '
    [ .[] | if type == "array" then .[] else error("not a list of pull requests") end
      | select(.merged_at != null and .merge_commit_sha == $sha and .base.ref == $base) ]
    | if length == 0 then "" else (.[0] | "\(.number) \(.head.sha)") end')

if [ -z "$PULL" ]; then
    [ "$ALLOW_DIRECT_PUSH" = "yes" ] || refuse "no merged pull request into $RELEASE_BRANCH has $SHA as its merge commit: nothing shows that a direct push was checked"
    verified direct-push
    echo "Release gate: $SHA came in without a pull request and ALLOW_DIRECT_PUSH=yes. NOT VERIFIED: the release must check it itself."
    exit 0
fi
NUMBER="${PULL%% *}"
HEAD_SHA="${PULL#* }"
[[ "$HEAD_SHA" =~ ^[0-9a-f]{40}$ ]] || refuse "pull request $NUMBER has no readable head commit"

api "$WORK/runs" "repos/$REPO/actions/runs?head_sha=$HEAD_SHA&per_page=100"
COUNTS=$(query "$WORK/runs" '"\(.[0].total_count) \([.[].workflow_runs[]] | length)"')
[ "${COUNTS%% *}" = "${COUNTS#* }" ] || refuse "the list of runs of $HEAD_SHA is incomplete (${COUNTS#* } of ${COUNTS%% *})"

# The latest pull_request run of every workflow file on the head: "<run id> <status> <conclusion> <name>".
query "$WORK/runs" --arg head "$HEAD_SHA" '
    [ .[].workflow_runs[] | select(.event == "pull_request" and .head_sha == $head) ]
    | group_by(.workflow_id)[] | max_by(.run_number)
    | "\(.id) \(.status) \(.conclusion // "none") \(.name)"' > "$WORK/latest"
[ -s "$WORK/latest" ] || refuse "no pull_request run exists on the head of pull request $NUMBER"

BAD=0
problem() {
    echo "Release gate: $1" >&2
    BAD=$((BAD + 1))
}

while read -r id status conclusion name; do
    if [ "$status" != "completed" ]; then
        problem "workflow \"$name\" (run $id) is $status"
        continue
    fi
    case "$conclusion" in
        success | skipped | neutral) ;;
        *) problem "workflow \"$name\" (run $id) concluded $conclusion" ;;
    esac
done < "$WORK/latest"

for entry in "${REQUIRED_WORKFLOWS[@]}"; do
    workflow="${entry%%::*}"
    jobs=""
    case "$entry" in
        *"::"*) jobs="${entry#*::}" ;;
    esac
    awk -v want="$workflow" '{ line = $0; sub(/^[^ ]+ [^ ]+ [^ ]+ /, "", line); if (line == want) print }' "$WORK/latest" > "$WORK/match"
    if [ ! -s "$WORK/match" ]; then
        problem "the required workflow \"$workflow\" did not run for the pull request"
        continue
    fi
    while read -r id status conclusion name; do
        if [ "$status" != "completed" ] || [ "$conclusion" != "success" ]; then
            problem "the required workflow \"$workflow\" (run $id) is $status with conclusion $conclusion, not success"
            continue
        fi
        [ -n "$jobs" ] || continue
        api "$WORK/jobs" "repos/$REPO/actions/runs/$id/jobs?filter=latest&per_page=100"
        IFS='|' read -r -a names <<< "$jobs"
        for job in "${names[@]}"; do
            result=$(query "$WORK/jobs" --arg job "$job" '[ .[].jobs[] | select(.name == $job) | .conclusion // "none" ] | if length == 0 then "missing" else (unique | join(",")) end')
            [ "$result" = "success" ] || problem "the required job \"$job\" of \"$workflow\" is $result, not success"
        done
    done < "$WORK/match"
done

[ "$BAD" -eq 0 ] || refuse "pull request $NUMBER was not green ($BAD problem(s) above)"
verified pull-request
echo "Release gate: pull request $NUMBER (head $HEAD_SHA) was green; $SHA may be released."
