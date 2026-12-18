# Requirements Traceability Matrix

Every requirement from `PROJECT_BRIEF.md` is listed with where it is implemented, how it was verified, and its **status from real execution** against Oracle AI Database 26ai Free 23.26.4 (ARM64, Docker).

**Status values:** **PASS** = executed and verified, with evidence in `evidence/`. **NOT VERIFIED** = implemented but not executed. **FAIL** = executed and did not work.

Test IDs (G01, B04, …) refer to `sql/13_validation_tests.sql` → `evidence/03_validation_tests.log` (80/80 PASS). Details are in [test-plan.md](test-plan.md).

## 1. Project-specific functions (brief §2)

| # | Requirement | Implementation | Verification | Status |
|---|---|---|---|---|
| F1 | Manage student, faculty, department data | `FACULTIES`, `DEPARTMENTS`, `STUDENTS`; `sp_register_student`; `v_student_directory` | A01–A07, F09, F12, F13; demo 9 | PASS |
| F2 | Manage teaching staff and courses | `INSTRUCTORS`, `COURSES`, `COURSE_OFFERINGS` (course per semester/section, instructor, capacity) | A04, C02, G06; demo 2 | PASS |
| F3 | Register / enroll students | `ENROLLMENTS`; `pkg_enrollment.enroll_student` (2 overloads), `drop_enrollment`; capacity trigger | B01–B13; demos 3–5 | PASS |
| F4 | Class schedules and classrooms | `CLASSROOMS`, `SCHEDULES`, `trg_schedules_clash` (room clash, instructor clash, room size) | C01–C04, G05, G06; `v_timetable` | PASS |
| F5 | Attendance and absence | `CLASS_SESSIONS`, `ATTENDANCE`, `pkg_academic.record_attendance`, `fn_absence_pct`, 25% exam bar | D01–D07, E03, E04, G07, G08; demos 6, 11 | PASS |
| F6 | Grades and publishing results | `GRADES` (virtual total), letter/points trigger, `GRADE_AUDIT`, `record_grade`, `publish_results`, GPA functions | E01–E12, G09; demos 7, 12 | PASS |
| F7 | Tuition fees and payments | `STUDENT_FEES` (virtual total/balance), `PAYMENTS`, sync + status triggers, `sp_generate_semester_fees`, `pkg_finance` | F01–F14, G03, G04, G10; demo 8 | PASS |

## 2. General technical requirements (brief §3)

### A. Database design & ERD
| Requirement | Evidence | Status |
|---|---|---|
| Entities and attributes identified | [database-design.md](database-design.md) §1; 16 tables | PASS |
| Relationships and cardinalities | database-design.md §2; ERD crow's-foot notation, `1 : N` / `1 : 1` labels | PASS |
| Primary and foreign keys | 16 PKs, 18 named FKs (`02_constraints_indexes.sql`); A01–A03 | PASS |
| ERD matches the implemented schema **exactly** | `docs/ERD.drawio` / `ERD.png` are **generated from the live data dictionary** (`scripts/generate_erd.sh`): 16 tables, 18 relationships | PASS |

### B. SQL implementation & constraints
| Requirement | Evidence | Status |
|---|---|---|
| Suitable data types | `NUMBER(p,s)` for money and marks, `DATE`/`TIMESTAMP`, `CHAR(14)` national ID, virtual columns for derived values | PASS |
| SQL operations and relationships | Seed (2,259-line script), views with joins, DML in packages; `evidence/01_run_all.log` | PASS |
| PRIMARY KEY | All 16 tables; A01 | PASS |
| FOREIGN KEY | 18 FKs; A02 (unknown parent), A03 (delete parent with children) | PASS |
| NOT NULL | All mandatory columns; A04 | PASS |
| UNIQUE | Codes, emails, national ID, (student, offering), (session, enrollment), receipt reference, …; A05, B03, D04, F05 | PASS |
| CHECK | Ranges, formats, enumerations, cross-column rules; A06–A13, F07 | PASS |
| Justified indexes, not indiscriminate | 10 indexes, each with a stated reason (database-design.md); G15 checks all exist | PASS |

### C. PL/SQL programming
| Requirement | Evidence | Status |
|---|---|---|
| Procedures | `sp_register_student`, `sp_generate_semester_fees` (+ 3 cursor procedures); F09–F13, demo 9 | PASS |
| Functions | `fn_letter_grade`, `fn_grade_points`, `fn_student_gpa`, `fn_absence_pct`, `fn_fee_balance`; E08–E12, F11, demo 10 | PASS |
| Cursors | Explicit cursors with OPEN/FETCH/CLOSE, parameters, nested, `%ROWCOUNT`, `%NOTFOUND`, `%ISOPEN`, `FOR UPDATE` / `WHERE CURRENT OF`; H01, H02, demo 11 | PASS |
| Triggers | 9 triggers (row and statement level); B12, B13, C01–C03, D01–D07, E02, F07, F08, demo 12 | PASS |
| Packages | `ums_errors`, `pkg_enrollment` (overloading, constants), `pkg_academic`, `pkg_finance` (private helper); demo 13 | PASS |
| Exception handling | Predefined (`NO_DATA_FOUND`, `DUP_VAL_ON_INDEX`), user-defined via `RAISE_APPLICATION_ERROR`, named exceptions (`PRAGMA EXCEPTION_INIT`), `WHEN OTHERS` clean-up; every negative test; demo 14 | PASS |
| Clear structure | Numbered scripts, one concern per file, header comments, `run_all.sql`; build fails on any INVALID object | PASS |

### D. Transaction management
| Requirement | Evidence | Status |
|---|---|---|
| COMMIT | `10_transactions_demo.sql` step 5: data visible after COMMIT (and to the next session) | PASS |
| ROLLBACK | Step 6: payment visible inside the transaction, gone after ROLLBACK; invoice back to UNPAID | PASS |
| SAVEPOINT / ROLLBACK TO | Steps 1–4: the mistaken MTH201 enrollment is undone, the student and CS311 enrollment remain | PASS |
| Data consistency | Step 7: a 2-installment unit is all-or-nothing; G03 and G04 (invoice = sum of payments) after every run | PASS |

### E. Concurrency control
| Requirement | Evidence | Status |
|---|---|---|
| Two real sessions | `scripts/concurrency_session.sh A` / `B` (manual) or `test_concurrency_auto.sh`; two separate Oracle sessions (different SIDs in the log) | PASS |
| Show the problem | Part 1: check-then-insert without a lock → IS321 enrolled 11 / capacity 10 | PASS |
| Locking / consistency explained | Part 2: `SELECT … FOR UPDATE` → B waits (`enq: TX - row lock contention`, seen in `v$session`), then is rejected with ORA-20004; final 10/10. [concurrency-demo.md](concurrency-demo.md) | PASS |

### F. Backup and recovery
| Requirement | Evidence | Status |
|---|---|---|
| Real backup | Data Pump `expdp` of schema UMS; RMAN compressed backup of the database + archived logs (ARCHIVELOG mode) | PASS |
| Real restore/recovery, verified | Data Pump: dropped table + deleted rows restored, 32/32 fingerprint lines identical (`evidence/06`). RMAN: datafile deleted from disk, RESTORE + RECOVER, fingerprint identical, a post-backup commit recovered from redo (`evidence/07`) | PASS |
| Documented procedure and limitations | [backup-recovery.md](backup-recovery.md) | PASS |

## 3. Data, environment and deliverables

| Requirement | Evidence | Status |
|---|---|---|
| Realistic data, about 30–40 rows per major table, Egyptian context, EGP | `tools/generate_seed.py` (deterministic); G12 (≥30 rows in 8 major tables); 40 students, 385 enrollments, 831 attendance rows | PASS |
| Coherent data (no contradictions) | G01–G14: no over-capacity, no clashes, invoices equal payments, grades match the scale, etc. | PASS |
| Oracle runs natively on ARM64, uniquely named Docker resources | `ums-g22-oracle`, `ums-g22-oradata`; `evidence/00_environment.log` | PASS |
| No other Docker resources changed | Only `ums-g22-*` resources were created; no prune, no deletes | PASS |
| No passwords in committed files | `.env` git-ignored; `.env.example` placeholders only; scripts send passwords via stdin / one-time parfile; logs checked for password strings | PASS |
| Not using SYS/SYSTEM for project work | All project objects are owned by `UMS`; SYSDBA only for user creation, ARCHIVELOG, RMAN | PASS |
| Required repository structure | See the README layout (script numbering differs on purpose, explained in the README) | PASS |
| 19 mandatory demo scenarios (§9) | [demo-guide.md](demo-guide.md); demos 1–14 → `evidence/08_live_demo.log`; 15–17 → `evidence/04`; 18 → `evidence/05`; 19 → `evidence/06`, `07` | PASS |
| Viva preparation | [viva-qa.md](viva-qa.md) (EN), [viva-notes-ar.md](viva-notes-ar.md) (AR) | PASS |
