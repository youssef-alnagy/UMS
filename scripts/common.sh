#!/usr/bin/env bash
# common.sh — shared settings and helpers, sourced by the other scripts.
# Never prints passwords. Passwords reach SQL*Plus through stdin, not argv.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ ! -f "$ROOT/.env" ]]; then
  echo "ERROR: $ROOT/.env not found. Copy .env.example to .env and set the passwords." >&2
  exit 1
fi
set -a
# shellcheck disable=SC1091
source "$ROOT/.env"
set +a

ORACLE_CONTAINER="${ORACLE_CONTAINER:-ums-g22-oracle}"
ORACLE_VOLUME="${ORACLE_VOLUME:-ums-g22-oradata}"
ORACLE_IMAGE="${ORACLE_IMAGE:-container-registry.oracle.com/database/free:latest}"
ORACLE_HOST_PORT="${ORACLE_HOST_PORT:-1521}"
ORACLE_PDB="${ORACLE_PDB:-FREEPDB1}"
# Paths as seen INSIDE the container (bind mounts created by setup_oracle.sh)
C_PROJECT=/opt/ums                 # project folder, read-only
C_BACKUP=/opt/oracle/backup        # ./backups on the Mac, read-write

# Run SQL*Plus as SYSDBA inside the container using OS authentication
# (no password needed: the 'oracle' OS user is in the DBA group).
# Usage: sql_sysdba < script.sql     or     echo "select 1 from dual;" | sql_sysdba
sql_sysdba() {
  docker exec -i "$ORACLE_CONTAINER" sqlplus -s -L / as sysdba
}

# Run SQL*Plus as the project user UMS. The CONNECT line (with the password)
# is written to stdin, then everything the caller pipes in follows.
# Usage: sql_ums < commands.sql   (commands may use @/opt/ums/sql/xx.sql)
sql_ums() {
  { printf 'SET VERIFY OFF\nCONNECT ums/"%s"@//localhost:1521/%s\n' "$UMS_PASSWORD" "$ORACLE_PDB"; cat; } \
    | docker exec -i "$ORACLE_CONTAINER" sqlplus -s -L /nolog
}

require_container_running() {
  if [[ "$(docker inspect -f '{{.State.Running}}' "$ORACLE_CONTAINER" 2>/dev/null)" != "true" ]]; then
    echo "ERROR: container $ORACLE_CONTAINER is not running. Start it with: docker start $ORACLE_CONTAINER" >&2
    exit 1
  fi
}
