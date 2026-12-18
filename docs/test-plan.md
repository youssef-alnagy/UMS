# Test Plan and Results

All tests are automated and were executed against the live Oracle 26ai database.
Results below are copied from the real logs in `evidence/`. Nothing is hand-written.

## How to run
```
./scripts/run_all.sh     # clean rebuild (drops and recreates user UMS)
./scripts/run_tests.sh   # validation tests + transaction demo
```

**How a test works.** Each test runs in its own PL/SQL block. It is either a positive check (the expected result occurred) or a negative check (the operation **must fail with a specific error code**, e.g. ORA-20004 *offering full*). A negative test that does not raise its expected code is a FAIL. All changes are rolled back at the end, so the suite can run any number of times.

## Summary: 80 passed, 0 failed, 80 total

| Suite | Evidence | Result |
|---|---|---|
| Validation tests (below) | `evidence/03_validation_tests.log` | **80/80 PASS** |
| Transactions: COMMIT / ROLLBACK / SAVEPOINT | `evidence/04_transactions_demo.log` | PASS (each step's expected state verified in the log) |
| Two-session concurrency | `evidence/05_concurrency_session_a.log`, `_b.log` | PASS (overbooking 11/10 without a lock; B blocked on `enq: TX - row lock contention`, then rejected with ORA-20004, final 10/10) |
| Logical backup + restore (Data Pump) | `evidence/06_datapump_recovery.log` | PASS (32/32 fingerprint lines identical) |
| Physical backup + media recovery (RMAN) | `evidence/07_rman_recovery.log` | see [backup-recovery.md](backup-recovery.md) |
| Live demo scenarios 1–14 | `evidence/08_live_demo.log` | PASS (every error in the log is an intended rejection) |

## G. Integrity of the seeded data

| ID | Test | Result | Actual output (truncated) |
|---|---|---|---|
| G01 | all PL/SQL objects and views are VALID | PASS | 0 invalid |
| G02 | no offering is over capacity | PASS | 0 over capacity |
| G03 | amount_paid = SUM(payments) for every invoice | PASS | 0 mismatches |
| G04 | fee status agrees with amounts | PASS | 0 inconsistent |
| G05 | no classroom double-booking | PASS | 0 clashes |
| G06 | no instructor double-booking | PASS | 0 clashes |
| G07 | attendance only for own course, only held sessions | PASS | 0 bad rows |
| G08 | session dates match weekday and semester | PASS | 0 bad sessions |
| G09 | letter grade/points agree with the grade scale | PASS | 0 mismatches |
| G10 | tuition = credit hours x faculty rate | PASS | 0 wrong invoices |
| G11 | dropped enrollments have no grades | PASS | 0 rows |
| G12 | brief row targets (>=30) met for 8 major tables | PASS | 8/8 tables |
| G13 | current invoices include PAID, PARTIAL and UNPAID | PASS | 3 distinct statuses |
| G14 | attendance has PRESENT, ABSENT, LATE and EXCUSED | PASS | 4 distinct statuses |
| G15 | all 10 justified secondary indexes exist | PASS | 10/10 indexes |

## A. Constraints (PK, FK, NOT NULL, UNIQUE, CHECK)

| ID | Test | Result | Actual output (truncated) |
|---|---|---|---|
| A01 | PRIMARY KEY: duplicate faculty_id rejected | PASS | got ORA-00001: unique constraint (UMS.PK_FACULTIES) violated on table UMS.FACULTIES columns (FACULTY_ID) ORA-03301: (ORA-00001 det |
| A02 | FOREIGN KEY: unknown department rejected | PASS | got ORA-02291: integrity constraint (UMS.FK_STUDENTS_DEPARTMENT) violated - parent key not found |
| A03 | FOREIGN KEY: delete department with students rejected | PASS | got ORA-02292: integrity constraint (UMS.FK_COURSES_DEPARTMENT) violated - child record found |
| A04 | NOT NULL: course without title rejected | PASS | got ORA-01400: cannot insert NULL into ("UMS"."COURSES"."COURSE_TITLE") |
| A05 | UNIQUE: duplicate student e-mail rejected | PASS | got ORA-00001: unique constraint (UMS.UQ_STUDENTS_EMAIL) violated on table UMS.STUDENTS columns (EMAIL) ORA-03301: (ORA-00001 deta |
| A06 | CHECK: gender must be M/F | PASS | got ORA-02290: check constraint (UMS.CK_STUDENTS_GENDER) violated |
| A07 | CHECK: national ID must be 14 digits | PASS | got ORA-02290: check constraint (UMS.CK_STUDENTS_NID) violated |
| A08 | CHECK: final mark above 50 rejected | PASS | got ORA-02290: check constraint (UMS.CK_GRADES_FINAL) violated |
| A09 | CHECK: negative payment rejected | PASS | got ORA-02290: check constraint (UMS.CK_PAYMENTS_AMOUNT) violated |
| A10 | CHECK: schedule must end after it starts | PASS | got ORA-02290: check constraint (UMS.CK_SCHEDULES_ORDER) violated |
| A11 | CHECK: LATE needs minutes_late > 0 | PASS | got ORA-02290: check constraint (UMS.CK_ATTENDANCE_LATE) violated |
| A12 | CHECK: semester end date after start date | PASS | got ORA-02290: check constraint (UMS.CK_SEMESTERS_DATES) violated |
| A13 | CHECK: incomplete result cannot be published | PASS | got ORA-02290: check constraint (UMS.CK_GRADES_PUBLISH_COMPLETE) violated |

## B. Registration

| ID | Test | Result | Actual output (truncated) |
|---|---|---|---|
| B01 | successful registration (20230001 -> CS311) | PASS | enrollment 386, seats 40 -> 39 |
| B02 | duplicate registration rejected (package) | PASS | got ORA-20005: Student 1 is already enrolled in offering 21 (enrollment 386) |
| B03 | duplicate registration rejected (UNIQUE constraint) | PASS | got ORA-00001: unique constraint (UMS.UQ_ENROLLMENTS_STUDENT_OFFERING) violated on table UMS.ENROLLMENTS columns (STUDENT_ID, OFFE |
| B04 | full offering AI321 rejects registration | PASS | got ORA-20004: Offering 27 is full (capacity 12) |
| B05 | suspended student cannot register | PASS | got ORA-20017: Student 18 is SUSPENDED and cannot register |
| B06 | closed past-semester offering rejected | PASS | got ORA-20003: Offering 1 is not open for registration (offering CLOSED, semester COMPLETED) |
| B07 | unknown student rejected | PASS | caught named exception ums_errors.e_student_not_found |
| B08 | unknown course offering rejected | PASS | got ORA-20002: No offering of XX999 section 1 in 2026-FALL |
| B09 | credit-hour limit (18) enforced | PASS | ORA-20006: Credit limit exceeded: 18 + 2 > 18 credit hours |
| B10 | drop keeps history; re-registration re-activates same row | PASS | enrollment 386 DROPPED then ENROLLED again |
| B11 | dropping a non-existent enrollment rejected | PASS | got ORA-20018: No active enrollment -1 to drop |
| B12 | trigger blocks direct INSERT into a full offering | PASS | got ORA-20004: Offering 27 is full: 13 active enrollments exceed capacity 12 ORA-06512: at "UMS.TRG_ENROLLMENTS_CAPACITY", line 14 |
| B13 | capacity cannot drop below enrolled count | PASS | got ORA-20004: Cannot reduce capacity to 5: 12 students are already enrolled ORA-06512: at "UMS.TRG_OFFERINGS_CAPACITY_GUARD", lin |

## C. Timetable and classrooms

| ID | Test | Result | Actual output (truncated) |
|---|---|---|---|
| C01 | room double-booking rejected | PASS | got ORA-20007: Room B1-105 is double-booked on SUN (08:30-10:30 vs 08:30-10:30) ORA-06512: at "UMS.TRG_SCHEDULES_CLASH", line 22 O |
| C02 | instructor double-booking rejected | PASS | got ORA-20008: Instructor STF-1001 (Hany Abdel-Rahman) is double-booked on SUN (08:30-10:30 vs 08:30-10:30) |
| C03 | room smaller than offering capacity rejected | PASS | got ORA-20009: Room B3-301 (capacity 25) is too small for offering 28 (capacity 80) ORA-06512: at "UMS.TRG_SCHEDULES_CLASH", line |
| C04 | adjacent (non-overlapping) slot accepted | PASS | MON 17:15-19:00 |

## D. Sessions and attendance

| ID | Test | Result | Actual output (truncated) |
|---|---|---|---|
| D01 | session on the wrong weekday rejected | PASS | got ORA-20011: Session date 2026-11-30 is not a SUN (the scheduled weekday) ORA-06512: at "UMS.TRG_SESSIONS_BI_VALIDATE", line 15 |
| D02 | session outside the semester rejected | PASS | got ORA-20011: Session date 2027-01-24 is outside the semester dates ORA-06512: at "UMS.TRG_SESSIONS_BI_VALIDATE", line 20 ORA-040 |
| D03 | attendance recorded (LATE, 10 min) | PASS | session 115 |
| D04 | duplicate attendance for same session rejected | PASS | got ORA-20019: Attendance for student 20230006 in session 115 is already recorded |
| D05 | attendance for a student not in the course rejected | PASS | got ORA-20010: Student 20240006 is not enrolled in the course of session 115 (or the session does not exist) |
| D06 | trigger rejects attendance from another course | PASS | got ORA-20010: Enrollment 1 does not belong to the course of session 115 ORA-06512: at "UMS.TRG_ATTENDANCE_BI_VALIDATE", line 19 O |
| D07 | attendance for a cancelled session rejected | PASS | got ORA-20011: Session 19 was cancelled ORA-06512: at "UMS.TRG_ATTENDANCE_BI_VALIDATE", line 26 ORA-04088: error during execution |

## E. Grades, results and GPA

| ID | Test | Result | Actual output (truncated) |
|---|---|---|---|
| E01 | final mark entered -> total, letter and points computed | PASS | 20.5+13.5+45 = 79 -> B (3) |
| E02 | trigger wrote a GRADE_AUDIT row for the change | PASS | audit rows 0 -> 1 |
| E03 | barred student (absence 37.5%) cannot get a final mark | PASS | got ORA-20013: Student is barred from the final exam: absence 37.5% > 25% |
| E04 | borderline absence 25.0% is allowed (rule is > 25%) | PASS | absence 22.2% |
| E05 | published result cannot be changed | PASS | got ORA-20012: Result of enrollment 22 is already published and cannot be changed |
| E06 | publishing incomplete results rejected | PASS | got ORA-20016: 5 student(s) still have incomplete marks; results not published |
| E07 | complete results published; enrollments COMPLETED | PASS | 11 published, 11 completed |
| E08 | fn_student_gpa equals manual weighted average | PASS | function 2.18 = manual 2.18 |
| E09 | pkg_academic.semester_gpa (package function) works | PASS | cumulative 2.18 |
| E10 | grade scale boundaries 90/89.99/50/49.99 | PASS | A, A-, D, F, B+=3.3 |
| E11 | fn_letter_grade rejects a total above 100 | PASS | got ORA-20020: Total mark must be between 0 and 100, got 101 |
| E12 | fn_student_gpa raises for an unknown student | PASS | got ORA-20001: Student -1 does not exist |

## F. Fees, payments and procedures

| ID | Test | Result | Actual output (truncated) |
|---|---|---|---|
| F01 | first payment on UNPAID invoice -> PARTIAL | PASS | paid 1000, balance 14100 |
| F02 | paying the exact balance -> PAID, balance 0 | PASS | status PAID |
| F03 | overpayment rejected | PASS | got ORA-20014: Payment of 1.00 EGP exceeds outstanding balance of 0.00 EGP ORA-06512: at "UMS.TRG_PAYMENTS_SYNC_FEE", line 18 ORA- |
| F04 | zero/negative amount rejected | PASS | got ORA-20014: Payment amount must be a positive number |
| F05 | duplicate receipt reference rejected | PASS | got ORA-20014: Payment reference TEST-PAY-0001 was already used |
| F06 | payment without an invoice rejected | PASS | got ORA-20015: No invoice for student 20240006 in 2026-FALL |
| F07 | trigger recomputes status (manual "PAID" ignored) | PASS | status stays UNPAID |
| F08 | deleting a payment reverses amount_paid and status | PASS | 15100 -> 1000, PARTIAL |
| F09 | sp_register_student generates the student code | PASS | code 20260001 |
| F10 | sp_generate_semester_fees: 6 cr x 1400 + 2500 services | PASS | 1 invoice, total 10900 EGP, UNPAID |
| F11 | fn_fee_balance returns invoice balance / 0 without invoice | PASS | balance 10900 |
| F12 | duplicate national ID rejected by sp_register_student | PASS | got ORA-20022: A student with national ID 30607070101145 or e-mail other.mail@std.ums.edu.eg is already registered |
| F13 | unknown department rejected by sp_register_student | PASS | got ORA-20021: Department code "MED" does not exist |
| F14 | pkg_finance.payment_status (package function) | PASS | 20230002 is PARTIAL |

## H. Cursors

| ID | Test | Result | Actual output (truncated) |
|---|---|---|---|
| H01 | sp_close_full_offerings closes full offerings (FOR UPDATE | PASS | 1 closed; AI321 is CLOSED |
| H02 | transcript of unknown student raises -20001 | PASS | got ORA-20001: Student "00000000" does not exist |

## Bugs found and fixed by these tests

Problems found during the first real run, and what was done about each:

| Problem | Fix |
|---|---|
| `trg_grades_audit` did not compile: `DELETING` used inside a SQL `VALUES` clause (ORA-00984) | Values are decided in PL/SQL first. The build now fails if any object is INVALID |
| The 10 secondary indexes were never created: a trailing `-- comment` after `;` stops SQL*Plus from running the statement, silently | Comments moved to their own lines; new test **G15** checks all 10 indexes exist |
| Data Pump restore *looked* successful, but the fingerprint compared only data | The fingerprint now also covers constraints, indexes and triggers per table |
| `expdp` does not accept a password on stdin | One-time parameter file (mode 600) inside the container, deleted after use; the password is never on a command line or in a log |
| Archived redo went to `$ORACLE_HOME/dbs/arch` (container layer, not persistent) | `log_archive_dest_1` now points into the `ums-g22-oradata` volume |
| Test bugs: ambiguous column (G section did not run), mutating-table call in B03, C02 had no qualifying data, D02 failed on the weekday rule instead of the semester rule | Each test rewritten so it exercises exactly the rule it names |
