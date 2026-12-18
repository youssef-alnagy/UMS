# Design Decisions (and how to defend them)

Each decision below lists what was chosen, why, and the alternative that was rejected.

## Platform

| Decision | Why | Rejected alternative |
|---|---|---|
| **Oracle AI Database 26ai Free 23.26** (official `container-registry.oracle.com/database/free`, **linux/arm64**) | The assignment requires PL/SQL. The official Free image runs natively on Apple Silicon, so it needs no emulation. It is free and includes RMAN and Data Pump. | x86 images under Rosetta/QEMU (slow, unsupported); third-party images (not official) |
| Full image, not `-lite` | Guarantees the backup tools (RMAN, Data Pump) needed for the graded backup/recovery section | Lite image: smaller, but some components are removed |
| Docker volume `ums-g22-oradata` for datafiles; bind mount `./backups` for backups | The database survives container re-creation. Backups live **outside Docker** on the Mac, as a real backup should, and don't use Docker's limited disk. | Backups inside the container (lost together with it) |
| Port bound to `127.0.0.1` only | The database is not reachable from the network | `0.0.0.0` (exposed on Wi-Fi) |
| Dedicated user **UMS** with 6 system privileges + its own tablespace `UMS_DATA` | Least privilege: SYS/SYSTEM are never used for project work. The separate tablespace means its datafile can be lost and recovered on its own in the RMAN test. | Working as SYSTEM; using the USERS tablespace |
| Admin tasks use OS authentication (`sqlplus / as sysdba` inside the container) | No admin password in any script or log | Typing the SYS password in scripts |
| Passwords in a gitignored `.env`; passed to SQL\*Plus via **stdin** | Never on a command line (not visible in `ps`), never committed | Hard-coded passwords |

## Data model

| Decision | Why |
|---|---|
| **Course catalogue (`COURSES`) separated from `COURSE_OFFERINGS`** | A course such as CS301 exists once but is taught in many semesters and sections, by different instructors, with different capacities. Without the split, the title and credits would be repeated every term (an update anomaly). |
| **Instructor stored on the offering, not on the schedule** | One instructor per offering. Repeating it on every timetable slot could produce contradictions (3NF). |
| **`CLASS_SESSIONS` table** | Attendance must refer to a real, dated class meeting. A session belongs to a weekly slot, and a trigger checks that its date falls on the slot's weekday and inside the semester. |
| **`GRADES` 1:1 with `ENROLLMENTS`** | A grade only makes sense for a valid registration. `UNIQUE(enrollment_id)` turns the FK into a 1:1 relationship. |
| **Virtual columns** `total_mark`, `total_amount`, `balance` | Derived values are computed by Oracle, so they can never be stale. |
| **Kept `amount_paid` + `status` on the invoice (controlled denormalization)** | Fee lists are queried constantly. Triggers keep them in sync, and a CHECK constraint makes an inconsistent status physically impossible to store. |
| **Statuses instead of deletes** (enrollment `DROPPED`, session `CANCELLED`) | History is preserved. A dropped student can re-register, which reactivates the same row. |
| **`GRADE_AUDIT` without an FK** | Audit history must survive even if the grade row is deleted |
| **Identity columns `BY DEFAULT ON NULL`** + fixed IDs in the seed | Deterministic, repeatable data. New rows still get automatic IDs (identity counters are moved past the seed's highest ID with `START WITH LIMIT VALUE`). |
| **Natural keys kept UNIQUE** (student code, course code, ...) | People search by codes. Surrogate IDs are only for joins. |
| **Tuition rate per faculty** (`faculties.credit_hour_fee`) | Realistic (engineering costs more than commerce) and data-driven, not hard-coded |
| `FLOAT` never used for money | Floating point cannot represent 0.10 exactly. `NUMBER(10,2)` is exact. |

## Where rules live

**Constraints and triggers protect invariants; packages implement workflows.**

- **Invariants** must hold however data arrives, even from a raw `INSERT` in a SQL tool. Examples: no overbooking, no clashes, consistent fees, valid attendance. These are enforced by **constraints first** (fastest, declarative) and **triggers** where a constraint can't express the rule.
- **Workflow rules** apply to the normal business process. Examples: only ACTIVE students may register, the credit limit, the exam-bar rule, published results are frozen. These live in **packages**, which give specific, friendly errors and grouped APIs.
- **Statement-level triggers for multi-row checks.** Capacity and clash checks must read other rows of the same table. A row-level trigger can't do that: it would raise "mutating table" ORA-04091. A statement-level trigger runs once after the statement, when the table is stable.
- **No COMMIT inside procedures.** The caller owns the transaction, which is what makes the SAVEPOINT/ROLLBACK demo possible.

## Concurrency

- **Problem.** The classic race is check-then-act: two registrars both read "1 seat left" and both insert. Each session sees only *committed* data (Oracle's default READ COMMITTED isolation), so neither sees the other's insert.
- **Solution.** `pkg_enrollment.enroll_student` runs `SELECT … FOR UPDATE` on the **offering row** before counting seats. The second session waits for the first to COMMIT, then reads the new count and is rejected.
- **Why a row lock and not a table lock.** It is pessimistic locking on the smallest possible unit. Registrations for *other* courses are never blocked. We tested this, and the evidence is in `evidence/05_*`.
- **Why not SERIALIZABLE.** Oracle's SERIALIZABLE would raise ORA-08177 for one session. That works too, but the application would then have to retry. Explicit locking is simpler and makes the waiting visible.
- **Payments.** `trg_payments_sync_fee` locks the invoice row the same way, so two cashiers can't both accept the "last" payment.

## Backup and recovery

There are two complementary, actually tested methods:

1. **Data Pump (logical).** It protects against user errors such as a dropped table or deleted rows. It is portable, and the export can be moved between databases.
2. **RMAN in ARCHIVELOG mode (physical).** It protects against losing a datafile (a "media failure"). Because archived redo is replayed, recovery reaches the **last committed transaction**, not just the time of the backup.

Limitations are documented in [backup-recovery.md](backup-recovery.md). For example, the backups sit on the same Mac, so this is not an off-site backup.
