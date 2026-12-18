#!/usr/bin/env bash
# test_concurrency_auto.sh — runs the SAME two session scripts (11 and 12) as two
# real, independent database connections, pressing ENTER automatically at the
# right moments. Used to verify the demo and to capture evidence:
#   evidence/05_concurrency_session_a.log, evidence/05_concurrency_session_b.log
#
# Timeline (seconds after start):
#   0   A: reset, PART 1 insert (uncommitted), waits at [A1]
#   0   B: waits at [B0]
#   4   B: PART 1 insert + COMMIT, waits at [B1]
#   8   A: COMMIT -> overbooked; repair; PART 2 lock+enroll, waits at [A2]
#   12  B: PART 2 enroll_student -> BLOCKED on A's row lock
#   20  A: shows B waiting in v$session, COMMIT -> B released -> B rejected
#   24  A: final state + reset
source "$(dirname "$0")/common.sh"
require_container_running
mkdir -p "$ROOT/evidence"
LA="$ROOT/evidence/05_concurrency_session_a.log"
LB="$ROOT/evidence/05_concurrency_session_b.log"

( printf '@%s/sql/11_concurrency_session_a.sql\n' "$C_PROJECT"
  sleep 8;  echo          # [A1]
  sleep 12; echo          # [A2]
  sleep 4;  echo          # [A3]
  sleep 2;  echo EXIT ) | sql_ums > "$LA" 2>&1 &
PID_A=$!
sleep 1
( printf '@%s/sql/12_concurrency_session_b.sql\n' "$C_PROJECT"
  sleep 3;  echo          # [B0]
  sleep 8;  echo          # [B1]
  sleep 16; echo EXIT ) | sql_ums > "$LB" 2>&1 &
PID_B=$!
wait "$PID_A" "$PID_B"

echo "===================== SESSION A ====================="; cat "$LA"
echo "===================== SESSION B ====================="; cat "$LB"
