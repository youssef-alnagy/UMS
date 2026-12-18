#!/usr/bin/env bash
# sql.sh — run a project SQL file as UMS, or open an interactive UMS session.
#   ./scripts/sql.sh sql/16_live_demo.sql     run a file (path relative to the project)
#   ./scripts/sql.sh                          interactive SQL*Plus prompt (type EXIT to leave)
source "$(dirname "$0")/common.sh"
require_container_running
if [[ $# -ge 1 ]]; then
  printf 'SET SQLBLANKLINES ON\n@%s/%s\nEXIT\n' "$C_PROJECT" "$1" | sql_ums
else
  echo "Connected as UMS to ${ORACLE_PDB}. Type SQL; EXIT to leave."
  { printf 'SET SERVEROUTPUT ON\nSET LINESIZE 200\n'; cat; } | sql_ums
fi
