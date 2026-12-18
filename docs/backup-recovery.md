# Backup & Recovery

Two independent strategies are implemented and **actually executed**. Each is verified with a data fingerprint taken before the failure and after recovery.

| | Logical — Data Pump | Physical — RMAN |
|---|---|---|
| What is copied | Object definitions + rows (`.dmp` file) | Datafiles + archived redo (backup pieces) |
| Protects against | User error: dropped tables, bad deletes | Media failure: lost or corrupt datafile |
| Recovery point | Time of the export | **Last commit** (backup + archived redo replay) |
| Prerequisite | Directory object + READ/WRITE grant | ARCHIVELOG mode |
| Script | `scripts/test_recovery_datapump.sh` | `scripts/rman_enable_archivelog.sh`, `scripts/test_recovery_rman.sh` |
| Evidence | `evidence/06_datapump_recovery.log` | `evidence/07a_enable_archivelog.log`, `evidence/07_rman_recovery.log` |

## Where backups are stored
- `./backups/` on the Mac is bind-mounted into the container as `/opt/oracle/backup`, so backup files live **outside Docker** and do not use the Docker disk.
  - Data Pump: `backups/datapump/` (Oracle directory object `UMS_DP_DIR`).
  - RMAN: `backups/rman/`.
- `backups/` is git-ignored, so dump files are never committed.

## Verification method: fingerprint
`sql/14_backup_recovery.sql` prints one line per UMS table:

```
FINGERPRINT <table> rows=<count> hash=<SUM(ORA_HASH(all columns))>
FINGERPRINT STRUCTURE <table> pk=.. uq=.. fk=.. ck=.. indexes=<names> triggers=<name:status>
```

- **Data line.** Every column is included, with explicit `TO_CHAR` for dates, timestamps and numbers. Any changed, missing or extra row changes the hash.
- **Structure line.** This proves the restore also brought back each table's constraints, indexes and triggers, not just its rows.

16 tables × 2 lines = 32 lines. Recovery counts as successful only if all 32 lines are **identical** before and after (checked with `diff`).

## 1. Logical backup: Data Pump
1. Fingerprint the schema.
2. `expdp schemas=UMS directory=UMS_DP_DIR dumpfile=ums_<timestamp>.dmp …`
   - **Login handling.** Data Pump does not read a password from piped stdin, and a password on the command line would be visible in `ps`. So the script writes `userid=…` into a one-time parameter file inside the container (mode 600, created via stdin) and deletes it right after the job. The Data Pump log shows the password as `********`.
   - **Safety check.** The disaster step runs only if the dump file exists and the export log says *successfully completed*.
3. **Simulated disaster:**
   - `DROP TABLE payments PURGE` (the table is gone and the recycle bin is bypassed).
   - `DELETE FROM attendance; COMMIT` (all attendance is lost).
4. Confirm the damage: payments raises ORA-00942 and attendance has 0 rows.
5. Restore:
   ```
   impdp directory=UMS_DP_DIR dumpfile=ums_<timestamp>.dmp tables=PAYMENTS,ATTENDANCE table_exists_action=REPLACE
   ```
   This restores the tables together with their indexes, constraints, grants and triggers.
6. Recompile the schema (`DBMS_UTILITY.COMPILE_SCHEMA`), because objects that depended on the dropped table became INVALID.
7. Fingerprint again and `diff` it with step 1. The two must be identical.

**Limitation:** data created *after* the export is lost for the restored tables. This is acceptable for user-error recovery of static data, but not for a busy OLTP table. For that case, use RMAN.

## 2. Physical backup: RMAN (ARCHIVELOG)
1. **Enable ARCHIVELOG** (one time only; it restarts the instance):
   ```
   ALTER SYSTEM SET log_archive_dest_1='LOCATION=/opt/oracle/oradata/FREE/archivelog' SCOPE=BOTH;
   SHUTDOWN IMMEDIATE; STARTUP MOUNT; ALTER DATABASE ARCHIVELOG; ALTER DATABASE OPEN;
   ALTER PLUGGABLE DATABASE ALL OPEN; ALTER PLUGGABLE DATABASE FREEPDB1 SAVE STATE;
   ```
   Archived redo is written into the persistent volume `ums-g22-oradata`. The image's default, `$ORACLE_HOME/dbs/arch`, is inside the container's own filesystem and would be lost if the container were re-created.
2. **Full backup:**
   ```
   CONFIGURE RETENTION POLICY TO REDUNDANCY 1;
   BACKUP AS COMPRESSED BACKUPSET DATABASE PLUS ARCHIVELOG DELETE INPUT;
   DELETE NOPROMPT OBSOLETE;
   ```
   Only the newest backup is kept (about 570 MB on the Mac). Archived logs already copied into the backup are removed from the Docker volume to keep Docker disk use low.
   This writes to `/opt/oracle/backup/rman`, with control-file autobackup enabled.
3. **Change after the backup:** register a marker student and COMMIT. This change exists only in the redo and archive logs, not in the backup.
4. Fingerprint.
5. **Simulated media failure:**
   1. Delete the datafile `ums_data01.dbf` from disk (`rm`).
   2. Flush the buffer cache.
   3. Querying a UMS table now fails with ORA-01116 / ORA-01110 / ORA-27041 (file cannot be opened).
6. **Recovery:**
   ```
   ALTER DATABASE DATAFILE '<ums_data01.dbf>' OFFLINE;     -- in FREEPDB1
   RMAN> RESTORE DATAFILE '<ums_data01.dbf>';
   RMAN> RECOVER DATAFILE '<ums_data01.dbf>';
   ALTER DATABASE DATAFILE '<ums_data01.dbf>' ONLINE;
   ```
7. **Verification:**
   - The fingerprint is identical to step 4.
   - The marker student is present. It was committed after the backup, so it can only have come from replaying redo after the restore: complete recovery, no data loss.
8. Remove the marker student.

## Limitations (honest)
- Backups are stored on the **same Mac** as the database. A real deployment would copy them off-site or to object storage, and would schedule them (for example, a weekly full plus a daily incremental).
- Backups are not encrypted. For production, use RMAN encryption or Data Pump `ENCRYPTION=ALL`.
- Only datafile-level media recovery and table-level logical recovery are demonstrated. Full-database loss (control files and redo) and point-in-time recovery are out of scope.
- Free edition limits apply: no parallel RMAN channels and no block-change tracking.

## Results (final clean-rebuild run)
| Test | Result | Evidence |
|---|---|---|
| Data Pump: dropped `PAYMENTS` (164 rows) + deleted `ATTENDANCE` (831 rows) restored | **PASS**: 32/32 fingerprint lines identical, 0 invalid objects, invoices = sum of payments | `evidence/06_datapump_recovery.log` |
| RMAN: `ums_data01.dbf` deleted from disk → RESTORE + RECOVER | **PASS**: 32/32 fingerprint lines identical; marker student committed after the backup is present | `evidence/07_rman_recovery.log` |

### Issues found while testing (and fixed)
- **Missing indexes.** The first Data Pump run matched on data, but the indexes on the restored tables were missing. The cause was in the build, not Data Pump: the 10 secondary indexes had never been created, because of a SQL*Plus trailing-comment quirk. This led to adding the structure lines to the fingerprint and test G15.
- **Mac went to sleep.** During one RMAN run the Mac slept on battery and Docker Desktop stopped. The backup finished after wake-up, and the full test was re-run with `caffeinate`, where it passed. Lesson: keep the machine on power and awake during backups.
