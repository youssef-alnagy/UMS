#!/usr/bin/env bash
# run_tests.sh — runs the automated validation tests and the transaction demo,
# saving the outputs as evidence. Exit code 1 if any test FAILs.
#   evidence/03_validation_tests.log
#   evidence/04_transactions_demo.log
source "$(dirname "$0")/common.sh"
require_container_running
mkdir -p "$ROOT/evidence"

T="$ROOT/evidence/03_validation_tests.log"
printf '@%s/sql/13_validation_tests.sql\nEXIT\n' "$C_PROJECT" | sql_ums | tee "$T"

D="$ROOT/evidence/04_transactions_demo.log"
printf '@%s/sql/10_transactions_demo.sql\nEXIT\n' "$C_PROJECT" | sql_ums | tee "$D"

pass=$(grep -c '^PASS ' "$T" || true); fail=$(grep -c '^FAIL ' "$T" || true)
echo; echo "Validation tests: $pass PASS, $fail FAIL  (details: evidence/03_validation_tests.log)"
[[ "$fail" -eq 0 && "$pass" -gt 0 ]]
