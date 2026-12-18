#!/usr/bin/env bash
# run_all.sh — (re)builds the whole project database from scratch.
#   1. 00_create_user.sql as SYSDBA  (drops & recreates user UMS + tablespace)
#   2. sql/run_all.sql as UMS        (tables, constraints, PL/SQL, views, seed data)
# Output is also saved to evidence/01_run_all.log
# WARNING: destroys and recreates all UMS data (by design — repeatable build).
source "$(dirname "$0")/common.sh"
require_container_running
mkdir -p "$ROOT/evidence"
LOG="$ROOT/evidence/01_run_all.log"

{
  echo "### run_all.sh started $(date '+%Y-%m-%d %H:%M:%S')"
  echo "### Step 1: create user/tablespace (SYSDBA)"
  # DEFINE 1 passes the UMS password to the script via stdin (never on a command line)
  printf 'DEFINE 1="%s"\n@%s/sql/00_create_user.sql\nEXIT\n' "$UMS_PASSWORD" "$C_PROJECT" | sql_sysdba
  echo "### Step 2: build schema and load data (UMS)"
  printf '@%s/sql/run_all.sql\nEXIT\n' "$C_PROJECT" | sql_ums
  echo "### run_all.sh finished $(date '+%Y-%m-%d %H:%M:%S')"
} 2>&1 | tee "$LOG"
exit "${PIPESTATUS[0]}"
