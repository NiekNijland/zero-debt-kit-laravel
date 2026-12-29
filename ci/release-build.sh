#!/usr/bin/env bash

# The steps of a release build, in one place: the pull-request pipeline and the release pipeline run this same file, so a step that
# breaks, breaks before the merge. Copy to scripts/release-build.sh and replace every <placeholder>.
#
#   bash scripts/release-build.sh
#
# The tasks run one after another and the first that fails stops the run. Nothing here uploads, deploys, commits or pushes: the
# release pipeline does that after this script.

# >>> config: the project sets every value in this block
# The artifact that the "Package" task writes and the scan reads.
ARTIFACT="artifact.tar.gz"
# <<< config

set -euo pipefail

[ "$#" -eq 0 ] || {
    echo "Usage: bash scripts/release-build.sh" >&2
    exit 64
}

# A project without server-side rendering deletes the SSR task. The package task leaves out what artifact-scan.sh forbids, and the
# scan then proves it did.
TASKS=(
    "Install::<install the dependencies of each package manager from the lock file>"
    "Build::<production build of the client bundle and, where there is one, the server bundle>"
    "SSR boots alone::node scripts/ssr-selfcontained.mjs"
    "Bundle budgets::node scripts/bundle-budget.mjs"
    "Stable chunk names::node scripts/names-stable.mjs"
    "Package::<package the release into the file named by ARTIFACT>"
    "Scan self-test::bash scripts/artifact-scan.sh --self-test"
    "Artifact scan::bash scripts/artifact-scan.sh \"\$ARTIFACT\""
)

for task in "${TASKS[@]}"; do
    if [[ "${task#*::}" =~ \<[a-z][^\<\>]*\> ]]; then
        echo "Release build: the task \"${task%%::*}\" still holds a placeholder: replace it with the project's command. FAILS" >&2
        exit 1
    fi
done

export ARTIFACT
for task in "${TASKS[@]}"; do
    echo "Release build: ${task%%::*}"
    bash -euo pipefail -c "${task#*::}" || {
        echo "Release build: the task \"${task%%::*}\" failed. FAILS" >&2
        exit 1
    }
done
echo "Release build: every task passed."
