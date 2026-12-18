#!/usr/bin/env bash
# test_recovery_rman.sh — PHYSICAL backup + REAL media-failure recovery test (RMAN)
#
#  1. RMAN: compressed full database backup + archived logs -> backups/rman (on the Mac)
#  2. AFTER the backup, commit new work (a "marker" student) — this change exists
#     only in the redo log, not in the backup
#  3. fingerprint the data (the state we must get back)
#  4. MEDIA FAILURE: delete the UMS datafile ums_data01.dbf from disk
#  5. show that UMS data can no longer be read
#  6. take the datafile offline, RMAN RESTORE it from the backup, RECOVER it
#     (apply archived + online redo), bring it online
#  7. fingerprint again: must equal step 3, and the marker student must exist
#     (proves recovery went beyond the backup, up to the last commit)
#  8. remove the marker student (keep demo data clean)
# Evidence: evidence/07_rman_recovery.log      Prerequisite: rman_enable_archivelog.sh
source "$(dirname "$0")/common.sh"
require_container_running
LOG="$ROOT/evidence/07_rman_recovery.log"
DF=/opt/oracle/oradata/FREE/FREEPDB1/ums_data01.dbf
FP_BEFORE="$(mktemp)"; FP_AFTER="$(mktemp)"
fingerprint() { printf '@%s/sql/14_backup_recovery.sql\nEXIT\n' "$C_PROJECT" | sql_ums | grep FINGERPRINT; }
rman_run() { docker exec -i "$ORACLE_CONTAINER" rman target / ; }
# SYSDBA session switched into the PDB (datafile offline/online is a PDB-level operation)
sql_pdb_sysdba() { { echo "ALTER SESSION SET CONTAINER = ${ORACLE_PDB};"; cat; } | sql_sysdba; }

{
echo "### RMAN backup/recovery test — $(date '+%Y-%m-%d %H:%M:%S')"
echo "sysdba> SELECT log_mode FROM v\$database:"
echo "SELECT log_mode FROM v\$database;" | sql_sysdba

echo; echo "=== 1. RMAN full backup (compressed backupset, database + archived logs)"
rman_run <<SQL
CONFIGURE RETENTION POLICY TO REDUNDANCY 1;
CONFIGURE CONTROLFILE AUTOBACKUP ON;
CONFIGURE CONTROLFILE AUTOBACKUP FORMAT FOR DEVICE TYPE DISK TO '${C_BACKUP}/rman/cf_%F';
BACKUP AS COMPRESSED BACKUPSET DATABASE FORMAT '${C_BACKUP}/rman/db_%d_%T_%U'
  PLUS ARCHIVELOG FORMAT '${C_BACKUP}/rman/arc_%d_%T_%U' DELETE INPUT;
# keep disk use low: only the newest backup is kept (older ones become obsolete),
# and archived logs already copied into the backup are removed from the volume
DELETE NOPROMPT OBSOLETE;
LIST BACKUP OF DATAFILE '${DF}' SUMMARY;
EXIT
SQL
echo "Backup pieces on the Mac:"; ls -lh "$ROOT/backups/rman" | sed 's/^/    /'

echo; echo "=== 2. Work committed AFTER the backup (only in the redo log)"
sql_ums <<'SQL'
SET SERVEROUTPUT ON
SET FEEDBACK OFF
VARIABLE sid NUMBER
VARIABLE code VARCHAR2(10)
EXEC sp_register_student('Recovery', 'Marker', '30601010199990', 'M', DATE '2006-01-01', 'recovery.marker@std.ums.edu.eg', NULL, 'CS', 2026, :sid, :code)
COMMIT;
PROMPT committed after backup.
SQL

echo; echo "=== 3. Fingerprint of the current (latest committed) state"
fingerprint | tee "$FP_BEFORE"

echo; echo "=== 4. MEDIA FAILURE: deleting ${DF}"
docker exec "$ORACLE_CONTAINER" ls -l "$DF"
docker exec "$ORACLE_CONTAINER" rm -f "$DF"
docker exec "$ORACLE_CONTAINER" ls -l "$DF" 2>&1 || true
echo "ALTER SYSTEM FLUSH BUFFER_CACHE;" | sql_sysdba   # force reads to go to disk

echo; echo "=== 5. Users can no longer read UMS data (expected error ORA-01116/ORA-01110)"
sql_ums <<'SQL'
WHENEVER SQLERROR CONTINUE
SELECT COUNT(*) FROM students;
SQL

echo; echo "=== 6. RESTORE + RECOVER the datafile with RMAN"
sql_pdb_sysdba <<SQL
ALTER DATABASE DATAFILE '${DF}' OFFLINE;
EXIT
SQL
rman_run <<SQL
RESTORE DATAFILE '${DF}';
RECOVER DATAFILE '${DF}';
EXIT
SQL
sql_pdb_sysdba <<SQL
ALTER DATABASE DATAFILE '${DF}' ONLINE;
SELECT file_name, online_status FROM dba_data_files WHERE tablespace_name = 'UMS_DATA';
EXIT
SQL

echo; echo "=== 7. Verify: fingerprint after recovery vs. before the failure"
fingerprint | tee "$FP_AFTER"
if diff -u "$FP_BEFORE" "$FP_AFTER" >/dev/null; then
  echo "RESULT: PASS — all $(wc -l < "$FP_AFTER" | tr -d ' ') fingerprint lines (data + structure) identical after RESTORE + RECOVER."
else
  echo "RESULT: FAIL — differences:"; diff -u "$FP_BEFORE" "$FP_AFTER" || true
fi
sql_ums <<'SQL'
SET FEEDBACK OFF
SELECT student_code, first_name, last_name, 'committed AFTER the backup -> recovered from redo' AS note
  FROM students WHERE national_id = '30601010199990';
SQL

echo; echo "=== 8. Clean-up: remove the marker student"
sql_ums <<'SQL'
SET FEEDBACK ON
DELETE FROM students WHERE national_id = '30601010199990';
COMMIT;
SQL
echo "### finished $(date '+%Y-%m-%d %H:%M:%S')"
} 2>&1 | tee "$LOG"
rm -f "$FP_BEFORE" "$FP_AFTER"
