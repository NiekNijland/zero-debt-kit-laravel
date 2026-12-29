# Scenarios PL*: the runner of the proof itself. Sourced by ../proof.sh with its helpers in scope (check, KIT, SHELL_BIN).

# The runner itself: the parts of a full run and the list it is compared with.
pl_proof() {
    env -u PROOF_ONLY -u PROOF_SHARD -u PROOF_AUDIT "$@" "$SHELL_BIN" "$KIT/tools/proof/proof.sh"
}
check PL01 "PROOF_JOBS that is no number from 1 stops the run" fail '^Proof: PROOF_JOBS must be a number from 1, not: 0$' pl_proof PROOF_JOBS=0 PROOF_LIST=
check PL02 "PROOF_LIST prints the ids of the helpers that wrap check" 0 '^SH01 WK22 WK60 $' eval 'pl_proof PROOF_LIST=1 | grep -x -E "WK22|WK60|SH01" | sort | tr "\n" " "'
