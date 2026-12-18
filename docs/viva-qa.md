# Likely Viva Questions — short answers

## Design & ERD
1. **Why separate `COURSES` and `COURSE_OFFERINGS`?** The catalogue entry (title, credits) exists once. An offering is that course in one semester/section with an instructor and a capacity. Without the split, course data would repeat every term (update anomaly).
2. **How is the many-to-many between students and courses resolved?** Through `ENROLLMENTS` (student_id, offering_id), with `UNIQUE(student_id, offering_id)`.
3. **Which relationship is 1:1?** ENROLLMENTS → GRADES: the FK `grades.enrollment_id` is also UNIQUE.
4. **Why surrogate keys if natural keys exist?** Natural keys (student code, national ID) can change or be mistyped. A surrogate ID is short, stable and fast to join. Natural keys are still protected by UNIQUE.
5. **Is the schema normalized?** Yes, to 3NF. Derived values are virtual columns. The only denormalization (`amount_paid`/`status` on invoices) is kept consistent by triggers and a CHECK constraint.
6. **Why does `GRADE_AUDIT` have no FK?** The audit trail must survive even if the grade row is deleted.

## SQL & constraints
7. **Name every constraint type you used.**
   - PRIMARY KEY on all 16 tables.
   - 18 FOREIGN KEYs.
   - NOT NULL on mandatory columns.
   - UNIQUE on every natural key.
   - CHECK constraints for ranges, formats and enumerations, plus two multi-column CHECKs (status consistency, publish completeness).
8. **Why index `enrollments(offering_id, status)`?** Every registration counts the active students of an offering. Indexing the FK also prevents a full child-table lock when a parent row changes.
9. **Why `NUMBER(10,2)` for money?** Exact decimal arithmetic. Floating point can't store 0.10 exactly.

## PL/SQL
10. **Procedure vs function?** A function returns a value and can be used inside SQL (`SELECT fn_student_gpa(id) …`). A procedure performs an action and returns results through OUT parameters.
11. **What is a package and why use one?** A spec (public interface) plus a body (implementation). Packages group related logic, hide private helpers (`pkg_finance.find_fee_id`), allow overloading (`enroll_student` by IDs or by codes) and keep state.
12. **Explicit vs implicit cursor?** Every SQL statement has an implicit cursor. An explicit cursor is declared and controlled with OPEN/FETCH/CLOSE and attributes like `%NOTFOUND`, `%ROWCOUNT` and `%ISOPEN`. See `sp_print_transcript` (two cursors, one parameterised) and `sp_close_full_offerings` (`FOR UPDATE` + `WHERE CURRENT OF`).
13. **Row vs statement trigger?** A row trigger runs once per row and can use `:OLD`/`:NEW`. A statement trigger runs once per statement. Capacity and clash checks are statement-level because a row trigger may not query its own table (ORA-04091 mutating table).
14. **How are errors handled?**
    - **Predefined exceptions** (`NO_DATA_FOUND`, `DUP_VAL_ON_INDEX`) are translated into business errors with `RAISE_APPLICATION_ERROR(-200xx, message)`.
    - **`ums_errors`** maps each code to a named exception (`PRAGMA EXCEPTION_INIT`), so callers write `WHEN ums_errors.e_offering_full THEN …`.
    - **`WHEN OTHERS … RAISE`** closes any open cursors, then re-raises the error.

## Transactions
15. **COMMIT vs ROLLBACK vs SAVEPOINT?** COMMIT makes changes permanent and visible to others. ROLLBACK undoes the whole transaction. ROLLBACK TO SAVEPOINT undoes only the work after the savepoint, and the transaction continues.
16. **What happens when one statement fails?** Only that statement is rolled back (statement-level atomicity). To undo the whole unit, the code catches the error and calls ROLLBACK (TO SAVEPOINT). See step 7 of the transaction demo.
17. **Why don't the procedures COMMIT?** The caller decides the transaction boundary. Several calls can then form one atomic unit.

## Concurrency
18. **What anomaly did you demonstrate?** A race condition / lost update on the last seat. Under READ COMMITTED, two sessions both saw one free seat.
19. **How did you fix it?** With `SELECT … FOR UPDATE` on the offering row (pessimistic row-level locking). The second session waits, then re-counts and is rejected.
20. **Do readers block writers in Oracle?** No. Readers see a consistent committed snapshot built from undo, so only writers of the same row wait.

## Backup & recovery
21. **Logical vs physical backup?** Logical (Data Pump) exports objects and rows. It is portable and good for undoing user errors. Physical (RMAN) copies the datafiles. It is needed to recover from media failure, and with archived redo it is complete up to the last commit.
22. **Why ARCHIVELOG mode?** Without it, filled redo logs are overwritten, so you can only restore to the time of the backup. With it, RMAN restores the file and then replays every committed change made after the backup.
23. **How did you prove the recovery worked?** A fingerprint (row count + hash of every column of every row, per table) was taken before the failure and after recovery, and the two were identical. A student committed *after* the backup was present after recovery.
