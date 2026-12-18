--------------------------------------------------------------------------------
-- 00_create_user.sql
-- University Management System (Group 22) — schema owner setup
--
-- RUN AS : SYS (AS SYSDBA), connected to the pluggable database FREEPDB1
-- ARGS   : &1 = password for the UMS user (passed by scripts/run_all.sh from .env)
--
-- What it does
--   1. Drops the previous UMS user and UMS_DATA tablespace if they exist
--      (this makes the whole project re-runnable from scratch).
--   2. Creates a dedicated tablespace UMS_DATA. Keeping project data in its
--      own datafile lets us demonstrate a realistic RMAN datafile
--      restore/recovery without touching any other database file.
--   3. Creates the UMS user with ONLY the privileges the project needs
--      (least privilege — we never use SYS/SYSTEM for ordinary work).
--   4. Creates a Data Pump directory object for logical backups.
--
-- WARNING: re-running this script DESTROYS all UMS data (by design).
--------------------------------------------------------------------------------
SET ECHO OFF
SET VERIFY OFF
SET SERVEROUTPUT ON
WHENEVER SQLERROR EXIT SQL.SQLCODE

-- Make sure we are in the PDB, never in CDB$ROOT
ALTER SESSION SET CONTAINER = FREEPDB1;

-- 1. Clean up any previous installation --------------------------------------
DECLARE
  v_count NUMBER;
BEGIN
  SELECT COUNT(*) INTO v_count FROM dba_users WHERE username = 'UMS';
  IF v_count > 0 THEN
    -- Kill leftover UMS sessions (e.g. an open VS Code connection) so DROP USER works
    FOR s IN (SELECT sid, serial# FROM v$session WHERE username = 'UMS') LOOP
      EXECUTE IMMEDIATE 'ALTER SYSTEM KILL SESSION ''' || s.sid || ',' || s.serial# || ''' IMMEDIATE';
    END LOOP;
    EXECUTE IMMEDIATE 'DROP USER ums CASCADE';
    DBMS_OUTPUT.PUT_LINE('Dropped existing user UMS');
  END IF;

  SELECT COUNT(*) INTO v_count FROM dba_tablespaces WHERE tablespace_name = 'UMS_DATA';
  IF v_count > 0 THEN
    EXECUTE IMMEDIATE 'DROP TABLESPACE ums_data INCLUDING CONTENTS AND DATAFILES';
    DBMS_OUTPUT.PUT_LINE('Dropped existing tablespace UMS_DATA');
  END IF;
END;
/

-- 2. Dedicated tablespace with a fixed, easy-to-find datafile path
CREATE TABLESPACE ums_data
  DATAFILE '/opt/oracle/oradata/FREE/FREEPDB1/ums_data01.dbf'
  SIZE 50M AUTOEXTEND ON NEXT 10M MAXSIZE 500M;

-- 3. Project user -------------------------------------------------------------
CREATE USER ums IDENTIFIED BY "&1"
  DEFAULT TABLESPACE ums_data
  TEMPORARY TABLESPACE temp
  QUOTA UNLIMITED ON ums_data;

GRANT CREATE SESSION,
      CREATE TABLE,
      CREATE VIEW,
      CREATE SEQUENCE,
      CREATE PROCEDURE,
      CREATE TRIGGER
   TO ums;

-- Read-only access to the session view, used ONLY by the concurrency demo to
-- show (from session A) that session B is waiting on A's row lock.
GRANT SELECT ON sys.v_$session TO ums;

-- 4. Data Pump directory (mapped to the host folder ./backups via a bind mount)
CREATE OR REPLACE DIRECTORY ums_dp_dir AS '/opt/oracle/backup/datapump';
GRANT READ, WRITE ON DIRECTORY ums_dp_dir TO ums;

PROMPT User UMS, tablespace UMS_DATA and directory UMS_DP_DIR are ready.
