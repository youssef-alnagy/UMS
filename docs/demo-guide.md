# Instructor Demo Guide: the 19 mandatory scenarios

**Before you start.** The container must be running and the schema built:
```
docker start ums-g22-oracle        # if stopped
./scripts/run_all.sh               # only if you need a fresh rebuild (≈5 s)
```
The demo records are listed in [`demo-data-cheatsheet.md`](demo-data-cheatsheet.md).

**Fastest path.** `./scripts/sql.sh sql/16_live_demo.sql` runs scenarios 1–14 in one go and rolls everything back at the end, so it can be repeated as often as needed. Scenarios 15–19 use their own scripts, listed below.

| # | Scenario | How to show it | What to point out |
|---|---|---|---|
| 1 | All tables + row counts | `16_live_demo.sql` DEMO 1 (or `./scripts/sql.sh sql/15_row_counts.sql`) | 16 tables with realistic volumes (40 students, 385 enrollments, 831 attendance rows, …) |
| 2 | ERD + key relationships | Open `docs/ERD.png` (editable: `docs/ERD.drawio`); DEMO 2 joins faculty → department → student | Courses vs offerings split; ENROLLMENTS resolves M:N; GRADES is 1:1 with ENROLLMENTS |
| 3 | Successful registration | DEMO 3: `pkg_enrollment.enroll_student('20230001','CS311','2026-FALL')` | The new row appears and `v_offering_overview` seats_left drops by 1 |
| 4 | Duplicate enrollment rejected | DEMO 4: same call for 20250002 | ORA-20005, from the package check + `UNIQUE(student_id, offering_id)` |
| 5 | Capacity validation | DEMO 5: enroll into AI321 (12/12) | ORA-20004 "offering is full"; the statement-level trigger is a second safety net |
| 6 | Attendance + duplicate rejected | DEMO 6: a new week-9 CS311 session is created, then `pkg_academic.record_attendance` runs twice for 20230006 | First call succeeds; second gives ORA-20019 (`UNIQUE(session_id, enrollment_id)`) |
| 7 | Grades → result / GPA | DEMO 7: `record_grade` sets final mark 41 for each 2026-FALL course of 20230002 | Trigger fills letter + points; the virtual column computes the total; `fn_student_gpa` gives the GPA |
| 8 | Paid / partial / unpaid | DEMO 8: `v_fee_status` for 20230001 / 20230002 / 20250002 | Status is maintained by triggers; balance is a virtual column |
| 9 | Procedure | DEMO 9: `sp_register_student` | OUT parameters return the generated ID and student code |
| 10 | Function | DEMO 10: functions used inside a SELECT | `fn_student_gpa`, `fn_absence_pct`, `fn_fee_balance` |
| 11 | Explicit cursor | DEMO 11: `sp_report_exam_bar`, `sp_print_transcript` | OPEN/FETCH/CLOSE, a parameterised cursor, %ROWCOUNT, nested cursors |
| 12 | Trigger firing | DEMO 12: update a mark → `grade_audit` row; payment → invoice status changes | Audit trigger + payment-sync trigger |
| 13 | Package | DEMO 13: `pkg_finance.record_payment`, `pkg_academic.semester_gpa` | Spec/body, private helper, overloading |
| 14 | Exception handling | DEMO 14: suspended student, barred student's final mark, overpayment | Named exceptions from `ums_errors` caught by name |
| 15 | SAVEPOINT / ROLLBACK TO | `./scripts/sql.sh sql/10_transactions_demo.sql`, steps 1–4 | The mistaken MTH201 enrollment disappears, but the student and CS311 enrollment remain |
| 16 | COMMIT + verify | Same script, step 5 | Data is still there when queried after the COMMIT (and from another session) |
| 17 | Full ROLLBACK | Same script, steps 6–7 | The payment is visible before the ROLLBACK and gone after it; the all-or-nothing PL/SQL block |
| 18 | Two-session concurrency | Two terminals: `./scripts/concurrency_session.sh A` and `./scripts/concurrency_session.sh B` and follow the prompts ([concurrency-demo.md](concurrency-demo.md)) | Part 1 overbooks 11/10 with no lock; Part 2 shows B *waiting* (visible in v$session), then rejected |
| 19 | Backup + real recovery | `./scripts/test_recovery_datapump.sh` (≈30 s); `./scripts/test_recovery_rman.sh` (≈1 min; keep the Mac on power and awake) | Fingerprint diff is identical; for RMAN, the post-backup marker student survives |

All of these were executed during development. Logs are in `evidence/` and results are in [`test-plan.md`](test-plan.md).

## Connecting from VS Code (optional, for browsing)
Use the **SQL Developer** extension and create a new connection:
- User: `ums`
- Password: `UMS_PASSWORD` from your local `.env`
- Host: `localhost`
- Port: `1521`
- Type: **Service name** `FREEPDB1`
