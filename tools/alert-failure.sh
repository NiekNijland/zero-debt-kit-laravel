#!/usr/bin/env bash

# A run that nobody watches (the schedule, a push to the main branch) turns red without anyone seeing it. This script tells someone.
# Copy to scripts/alert-failure.sh; ci/github-actions-alert.yml calls it on GitHub, the GitLab and Bitbucket skeletons in a step
# that runs on failure.
#
#   ALERT_EVENT=schedule ALERT_CONCLUSION=failure ALERT_NAME=... ALERT_BRANCH=... ALERT_RUN_URL=... bash scripts/alert-failure.sh
#
# A failed scheduled run alerts at once. A failed push alerts when a neighbouring completed run on the same branch failed too:
# the one before it, or the one after it, because of two runs side by side the newer can fail first (two in a row);
# that history is read only where ALERT_WORKFLOW_ID, ALERT_RUN_NUMBER and GITHUB_REPOSITORY are set. Without it, or when it cannot
# be read, the failure alerts: a missed alert is the defect this script exists for.
#
# ALERT_CHANNEL=github (default): an issue titled after the workflow and the branch, or a comment on the open one (gh, jq,
# GH_TOKEN with issues: write). ALERT_CHANNEL=webhook: a POST of {"text": "..."} to ALERT_WEBHOOK_URL (curl, jq).
# Exit 0: nothing to alert, or the alert was delivered. Exit 1: an alert was due and was not delivered.

# >>> config: the project sets every value in this block
# The events whose every failure alerts. Any other event needs two failures in a row.
ALERT_AT_ONCE="schedule"
# <<< config

set -euo pipefail

fail() {
    echo "Alert: $1. THE ALERT WAS NOT DELIVERED" >&2
    exit 1
}

for variable in ALERT_EVENT ALERT_CONCLUSION ALERT_NAME ALERT_BRANCH ALERT_RUN_URL; do
    [ -n "$(eval "printf '%s' \"\${$variable:-}\"")" ] || {
        echo "Alert: $variable is not set. Usage: see the header of this script" >&2
        exit 64
    }
done
CHANNEL="${ALERT_CHANNEL:-github}"
case "$CHANNEL" in
    github | webhook) ;;
    *)
        echo "Alert: ALERT_CHANNEL is \"$CHANNEL\", not github or webhook" >&2
        exit 64
        ;;
esac

case "$ALERT_CONCLUSION" in
    success | skipped | neutral)
        echo "Alert: the run concluded $ALERT_CONCLUSION, nothing to report."
        exit 0
        ;;
esac

at_once=0
case " $ALERT_AT_ONCE " in
    *" $ALERT_EVENT "*) at_once=1 ;;
esac
# A cancelled push is one a newer push replaced. A cancelled scheduled run was cut off, by its time limit or by hand.
if [ "$ALERT_CONCLUSION" = "cancelled" ] && [ "$at_once" -eq 0 ]; then
    echo "Alert: a cancelled $ALERT_EVENT run is not a failure."
    exit 0
fi

command -v jq > /dev/null 2>&1 || fail "jq is not installed"

REASON="the $ALERT_EVENT run failed"
if [ "$at_once" -eq 0 ]; then
    REASON="the $ALERT_EVENT run failed, and the run before it was not read"
    if [ -n "${ALERT_WORKFLOW_ID:-}" ] && [ -n "${ALERT_RUN_NUMBER:-}" ] && [ -n "${GITHUB_REPOSITORY:-}" ] && command -v gh > /dev/null 2>&1; then
        BRANCH_QUERY=$(jq -rn --arg value "$ALERT_BRANCH" '$value | @uri')
        PREVIOUS=""
        if RUNS=$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/$ALERT_WORKFLOW_ID/runs?branch=$BRANCH_QUERY&event=$ALERT_EVENT&status=completed&per_page=50"); then
            PREVIOUS=$(jq -r --argjson number "$ALERT_RUN_NUMBER" '
                [ .workflow_runs[] | select(.conclusion != "cancelled" and .conclusion != "skipped") ] as $runs
                | [ ($runs | map(select(.run_number < $number)) | max_by(.run_number)), ($runs | map(select(.run_number > $number)) | min_by(.run_number)) ]
                | map(select(. != null) | .conclusion)
                | if any(.[]; . != "success" and . != "neutral") then "failed" else "passed" end' <<< "$RUNS") || PREVIOUS=""
        fi
        case "$PREVIOUS" in
            "") ;;
            passed)
                echo "Alert: the first failed $ALERT_EVENT run on $ALERT_BRANCH; the alert comes when the next one fails too."
                exit 0
                ;;
            *) REASON="two $ALERT_EVENT runs in a row failed" ;;
        esac
    fi
fi

TITLE="Unattended run failing: $ALERT_NAME on $ALERT_BRANCH"
TEXT="$REASON ($ALERT_CONCLUSION): $ALERT_RUN_URL"

if [ "$CHANNEL" = "webhook" ]; then
    [ -n "${ALERT_WEBHOOK_URL:-}" ] || fail "ALERT_WEBHOOK_URL is not set"
    command -v curl > /dev/null 2>&1 || fail "curl is not installed"
    BODY=$(jq -n --arg text "$TITLE: $TEXT" '{text: $text}')
    curl -sSf --max-time 30 -H 'Content-Type: application/json' --data "$BODY" "$ALERT_WEBHOOK_URL" > /dev/null || fail "the webhook refused the message"
    echo "Alert: sent to the webhook: $TITLE"
    exit 0
fi

command -v gh > /dev/null 2>&1 || fail "gh is not installed"
[ -n "${GITHUB_REPOSITORY:-}" ] || fail "GITHUB_REPOSITORY is not set"
# A list that cannot be read opens a new issue: a duplicate is better than silence.
NUMBER=""
if ISSUES=$(gh api --paginate "repos/$GITHUB_REPOSITORY/issues?state=open&per_page=100"); then
    NUMBER=$(jq -r -s --arg title "$TITLE" '[ .[][] | select(.title == $title and .pull_request == null) | .number ] | first // empty' <<< "$ISSUES") || NUMBER=""
fi
if [ -n "$NUMBER" ]; then
    gh api "repos/$GITHUB_REPOSITORY/issues/$NUMBER/comments" -f "body=$TEXT" > /dev/null || fail "cannot comment on issue $NUMBER"
    echo "Alert: commented on issue $NUMBER: $TITLE"
else
    gh api "repos/$GITHUB_REPOSITORY/issues" -f "title=$TITLE" -f "body=$TEXT" > /dev/null || fail "cannot open an issue"
    echo "Alert: opened an issue: $TITLE"
fi
