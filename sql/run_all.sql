--------------------------------------------------------------------------------
-- run_all.sql — builds the complete UMS schema and loads the sample data.
-- RUN AS : UMS (FREEPDB1), after 00_create_user.sql has been run as SYSDBA.
--          scripts/run_all.sh does both steps for you.
-- From VS Code / SQL Developer: open this file while connected as UMS and use
-- "Run Script" (F5); the @@ paths are relative to this file's folder.
--------------------------------------------------------------------------------
SET ECHO OFF
SET SERVEROUTPUT ON SIZE UNLIMITED
SET LINESIZE 200
SET PAGESIZE 100
WHENEVER SQLERROR EXIT SQL.SQLCODE

PROMPT ===== 01 tables =====
@@01_create_tables.sql
PROMPT ===== 02 constraints and indexes =====
@@02_constraints_indexes.sql
PROMPT ===== 03 functions =====
@@03_functions.sql
PROMPT ===== 04 triggers =====
@@04_triggers.sql
PROMPT ===== 05 procedures =====
@@05_procedures.sql
PROMPT ===== 06 cursor procedures =====
@@06_cursors.sql
PROMPT ===== 07 packages =====
@@07_packages.sql
PROMPT ===== 08 views =====
@@08_views.sql
PROMPT ===== 09 seed data =====
@@09_seed_data.sql

-- The identity-column resync (ALTER TABLE ... START WITH LIMIT VALUE) at the end
-- of the seed is DDL, so Oracle marks dependent code INVALID. It would recompile
-- automatically on first use; we recompile now so the status check is meaningful.
PROMPT ===== recompile schema =====
EXEC DBMS_UTILITY.compile_schema(schema => USER, compile_all => FALSE)

PROMPT ===== compilation errors (must be none) =====
COLUMN name FORMAT A30
COLUMN text FORMAT A100
SELECT name, type, line, position, text FROM user_errors ORDER BY name, sequence;

PROMPT ===== object status (all must be VALID) =====
COLUMN object_type FORMAT A14
COLUMN object_name FORMAT A30
SELECT object_type, object_name, status
  FROM user_objects
 WHERE object_type IN ('FUNCTION','PROCEDURE','PACKAGE','PACKAGE BODY','TRIGGER','VIEW')
 ORDER BY object_type, object_name;

SELECT COUNT(*) AS invalid_objects FROM user_objects WHERE status <> 'VALID';

-- Fail the build loudly (non-zero exit code) if anything is still invalid.
DECLARE
  v_bad PLS_INTEGER;
BEGIN
  SELECT COUNT(*) INTO v_bad FROM user_objects WHERE status <> 'VALID';
  IF v_bad > 0 THEN
    RAISE_APPLICATION_ERROR(-20999, v_bad || ' invalid object(s) - see list above');
  END IF;
  DBMS_OUTPUT.PUT_LINE('BUILD OK: all objects VALID');
END;
/

PROMPT ===== row counts =====
@@15_row_counts.sql
