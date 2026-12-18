--------------------------------------------------------------------------------
-- 14_backup_recovery.sql — DATA FINGERPRINT used to PROVE a backup was restored
-- RUN AS : UMS
--
-- Prints, for every UMS table, the exact row count and a hash of every column
-- of every row. If two fingerprints (before the disaster / after recovery) are
-- identical, the recovered data is identical — not just "the same number of
-- rows". Used by scripts/test_recovery_datapump.sh and scripts/test_recovery_rman.sh.
--
-- Backup & recovery methods used in this project (see docs/backup-recovery.md):
--   1. LOGICAL  : Data Pump export (expdp) of schema UMS -> dump file on the Mac;
--                 recovery = impdp of the lost tables. Protects against user
--                 errors (dropped table, deleted rows). Point-in-time = time of export.
--   2. PHYSICAL : RMAN backup of the database files in ARCHIVELOG mode;
--                 recovery = RESTORE the lost datafile + RECOVER (re-apply redo).
--                 Protects against media failure; recovers up to the last commit.
--------------------------------------------------------------------------------
SET SERVEROUTPUT ON SIZE UNLIMITED
SET FEEDBACK OFF
SET VERIFY OFF
SET LINESIZE 4000
SET TRIMOUT ON
DECLARE
  v_sql   VARCHAR2(32767);
  v_expr  VARCHAR2(32767);
  v_rows  NUMBER;
  v_hash  NUMBER;
BEGIN
  FOR t IN (SELECT table_name FROM user_tables ORDER BY table_name) LOOP
    v_expr := NULL;
    FOR c IN (SELECT column_name, data_type FROM user_tab_columns
               WHERE table_name = t.table_name ORDER BY column_id) LOOP
      v_expr := v_expr || CASE WHEN v_expr IS NOT NULL THEN q'[ || '|' || ]' END ||
                CASE
                  WHEN c.data_type = 'DATE'         THEN 'TO_CHAR(' || c.column_name || q'[, 'YYYY-MM-DD HH24:MI:SS')]'
                  WHEN c.data_type LIKE 'TIMESTAMP%' THEN 'TO_CHAR(' || c.column_name || q'[, 'YYYY-MM-DD HH24:MI:SS.FF6')]'
                  WHEN c.data_type = 'NUMBER'       THEN 'TO_CHAR(' || c.column_name || q'[, 'TM9', 'NLS_NUMERIC_CHARACTERS=''.,''')]'
                  ELSE c.column_name
                END;
    END LOOP;
    v_sql := 'SELECT COUNT(*), NVL(SUM(ORA_HASH(' || v_expr || ')), 0) FROM ' || t.table_name;
    EXECUTE IMMEDIATE v_sql INTO v_rows, v_hash;
    DBMS_OUTPUT.PUT_LINE('FINGERPRINT ' || RPAD(t.table_name, 18) || ' rows=' || LPAD(v_rows, 5) ||
                         ' hash=' || v_hash);
  END LOOP;

  -- STRUCTURE: a restore must bring back the table's constraints, indexes and
  -- triggers too, not only its rows. Counted per table (P/U/R/C constraints,
  -- indexes, triggers) and listed by name for indexes and triggers.
  FOR t IN (
    SELECT tb.table_name,
           (SELECT COUNT(*) FROM user_constraints c WHERE c.table_name = tb.table_name AND c.constraint_type = 'P') AS pk,
           (SELECT COUNT(*) FROM user_constraints c WHERE c.table_name = tb.table_name AND c.constraint_type = 'U') AS uq,
           (SELECT COUNT(*) FROM user_constraints c WHERE c.table_name = tb.table_name AND c.constraint_type = 'R') AS fk,
           (SELECT COUNT(*) FROM user_constraints c WHERE c.table_name = tb.table_name AND c.constraint_type = 'C') AS ck,
           (SELECT LISTAGG(i.index_name, ',') WITHIN GROUP (ORDER BY i.index_name)
              FROM user_indexes i WHERE i.table_name = tb.table_name) AS idx,
           (SELECT LISTAGG(g.trigger_name || ':' || g.status, ',') WITHIN GROUP (ORDER BY g.trigger_name)
              FROM user_triggers g WHERE g.table_name = tb.table_name) AS trg
      FROM user_tables tb ORDER BY tb.table_name) LOOP
    DBMS_OUTPUT.PUT_LINE('FINGERPRINT STRUCTURE ' || RPAD(t.table_name, 18) ||
                         ' pk=' || t.pk || ' uq=' || t.uq || ' fk=' || t.fk || ' ck=' || t.ck ||
                         ' indexes=' || NVL(t.idx, '-') || ' triggers=' || NVL(t.trg, '-'));
  END LOOP;
END;
/
