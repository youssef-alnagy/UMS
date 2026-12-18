#!/usr/bin/env bash
# test_recovery_datapump.sh — LOGICAL backup and a REAL restore test (Data Pump)
#
#  1. fingerprint the data                         (before)
#  2. expdp: export the whole UMS schema            -> backups/datapump/ums_<ts>.dmp (on the Mac)
#  3. disaster: DROP TABLE payments PURGE + DELETE all attendance rows, COMMIT
#  4. show the damage
#  5. impdp: restore the two tables from the dump   (TABLE_EXISTS_ACTION=REPLACE)
#  6. fingerprint again and compare with step 1     -> must be identical
#  7. re-run the integrity checks (13_validation_tests.sql section G)
# Evidence: evidence/06_datapump_recovery.log
source "$(dirname "$0")/common.sh"
require_container_running
LOG="$ROOT/evidence/06_datapump_recovery.log"
TS="$(date +%Y%m%d_%H%M%S)"
DUMP="ums_${TS}.dmp"
FP_BEFORE="$(mktemp)"; FP_AFTER="$(mktemp)"

# Data Pump does not read the password from piped stdin, and a password on the
# command line would be visible in `ps`. So the login goes into a parameter file
# that is written through stdin into the container (mode 600), used once, and
# deleted immediately afterwards.
PARFILE="/tmp/ums_dp_$$.par"
cleanup_parfile() { docker exec "$ORACLE_CONTAINER" rm -f "$PARFILE" 2>/dev/null || true; }
trap 'cleanup_parfile; rm -f "$FP_BEFORE" "$FP_AFTER"' EXIT
dp() { local tool="$1" rc=0; shift
  printf "userid='ums/\"%s\"@//localhost:1521/%s'\n" "$UMS_PASSWORD" "$ORACLE_PDB" \
    | docker exec -i "$ORACLE_CONTAINER" sh -c "umask 077; cat > $PARFILE"
  docker exec "$ORACLE_CONTAINER" "$tool" parfile="$PARFILE" "$@" || rc=$?
  cleanup_parfile
  return $rc; }
fingerprint() { printf '@%s/sql/14_backup_recovery.sql\nEXIT\n' "$C_PROJECT" | sql_ums | grep FINGERPRINT; }

{
echo "### Data Pump backup/recovery test — $(date '+%Y-%m-%d %H:%M:%S')"
echo; echo "=== 1. Fingerprint BEFORE backup"
fingerprint | tee "$FP_BEFORE"

echo; echo "=== 2. EXPORT schema UMS with expdp -> ${DUMP}"
dp expdp schemas=UMS directory=UMS_DP_DIR dumpfile="$DUMP" logfile="exp_${TS}.log" reuse_dumpfiles=yes 2>&1 \
  | grep -vE '^(Password:|$)' | sed 's/^/    /'
echo "    Dump file on the Mac:"; ls -l "$ROOT/backups/datapump/$DUMP" | sed 's/^/    /'
# Safety: never simulate the disaster unless the backup really exists.
if [ ! -s "$ROOT/backups/datapump/$DUMP" ] || ! grep -q "successfully completed" "$ROOT/backups/datapump/exp_${TS}.log"; then
  echo "ABORT: export did not complete successfully — disaster step skipped, no data touched."; exit 1
fi

echo; echo "=== 3. DISASTER: payments table dropped and all attendance deleted (committed)"
sql_ums <<'SQL'
SET FEEDBACK ON
DROP TABLE payments PURGE;
DELETE FROM attendance;
COMMIT;
SQL

echo; echo "=== 4. Damage check"
sql_ums <<'SQL'
SET FEEDBACK OFF
WHENEVER SQLERROR CONTINUE
SELECT COUNT(*) AS attendance_rows FROM attendance;
SELECT COUNT(*) AS payment_rows FROM payments;
SQL

echo; echo "=== 5. RESTORE the lost tables with impdp (TABLE_EXISTS_ACTION=REPLACE)"
dp impdp directory=UMS_DP_DIR dumpfile="$DUMP" logfile="imp_${TS}.log" \
  tables=PAYMENTS,ATTENDANCE table_exists_action=replace 2>&1 | grep -vE '^(Password:|$)' | sed 's/^/    /'

echo; echo "=== 6. Fingerprint AFTER restore, compared with BEFORE"
fingerprint | tee "$FP_AFTER"
if diff -u "$FP_BEFORE" "$FP_AFTER" >/dev/null; then
  echo "RESULT: PASS — all $(wc -l < "$FP_AFTER" | tr -d ' ') fingerprint lines are identical (per table: row count, content hash, constraints, indexes, triggers)."
else
  echo "RESULT: FAIL — differences:"; diff -u "$FP_BEFORE" "$FP_AFTER" || true
fi

echo; echo "=== 7. Restored objects are valid and business rules still hold"
sql_ums <<'SQL'
SET FEEDBACK OFF
-- Objects that depend on the re-created tables (views, functions, packages) are
-- marked INVALID by the DROP; Oracle would recompile them on first use anyway,
-- here we recompile explicitly so the status check below is meaningful.
EXEC DBMS_UTILITY.COMPILE_SCHEMA(schema => 'UMS', compile_all => FALSE)
SELECT object_name, object_type, status FROM user_objects
 WHERE object_name IN ('PAYMENTS', 'ATTENDANCE', 'TRG_PAYMENTS_SYNC_FEE', 'TRG_ATTENDANCE_BI_VALIDATE',
                       'FK_PAYMENTS_FEE', 'IX_PAYMENTS_FEE') ORDER BY object_name;
SELECT COUNT(*) AS invalid_objects FROM user_objects WHERE status <> 'VALID';
SELECT COUNT(*) AS fees_not_matching_payments FROM student_fees f
 WHERE f.amount_paid <> (SELECT NVL(SUM(p.amount), 0) FROM payments p WHERE p.fee_id = f.fee_id);
SQL
echo "### finished $(date '+%Y-%m-%d %H:%M:%S')"
} 2>&1 | tee "$LOG"

