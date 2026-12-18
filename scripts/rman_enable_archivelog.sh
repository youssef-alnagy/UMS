#!/usr/bin/env bash
# rman_enable_archivelog.sh — switches the database to ARCHIVELOG mode (one-time).
#
# Why: in NOARCHIVELOG mode Oracle overwrites its online redo logs, so a lost
# datafile can only be restored to the moment of the last (cold) backup. In
# ARCHIVELOG mode every filled redo log is kept (archived), which allows
#   * hot (online) RMAN backups while users keep working, and
#   * COMPLETE recovery: restore the file, then replay all redo up to the
#     last committed transaction.
# Requires a short database restart (SHUTDOWN IMMEDIATE / STARTUP MOUNT).
source "$(dirname "$0")/common.sh"
require_container_running
LOG="$ROOT/evidence/07a_enable_archivelog.log"
# Archived redo goes into the persistent volume (ums-g22-oradata), not into the
# container's own filesystem ($ORACLE_HOME/dbs/arch is the default), so it
# survives a container re-create — RMAN needs it for complete recovery.
ARCH_DIR=/opt/oracle/oradata/FREE/archivelog
{
echo "### enable ARCHIVELOG — $(date '+%Y-%m-%d %H:%M:%S')"
docker exec "$ORACLE_CONTAINER" mkdir -p "$ARCH_DIR"
sql_sysdba <<SQL
SET FEEDBACK ON
SET LINESIZE 150
COLUMN name FORMAT A45
COLUMN value FORMAT A60
SELECT log_mode FROM v\$database;
SELECT name, value FROM v\$parameter WHERE name IN ('db_recovery_file_dest', 'log_archive_dest_1');
ALTER SYSTEM SET log_archive_dest_1 = 'LOCATION=${ARCH_DIR}' SCOPE = BOTH;
SHUTDOWN IMMEDIATE
STARTUP MOUNT
ALTER DATABASE ARCHIVELOG;
ALTER DATABASE OPEN;
ALTER PLUGGABLE DATABASE ALL OPEN;
ALTER PLUGGABLE DATABASE FREEPDB1 SAVE STATE;
SELECT log_mode FROM v\$database;
ARCHIVE LOG LIST
SELECT name, open_mode FROM v\$pdbs;
ALTER SYSTEM ARCHIVE LOG CURRENT;
EXIT
SQL
echo "### done $(date '+%Y-%m-%d %H:%M:%S')"
} 2>&1 | tee "$LOG"
