--------------------------------------------------------------------------------
-- 10_transactions_demo.sql — COMMIT, ROLLBACK, SAVEPOINT and data consistency
-- RUN AS : UMS          Re-runnable: step 0 removes the demo student of a previous run.
--
-- Story: a registrar registers a new student, enrolls her, makes a mistake,
-- undoes only the mistake (ROLLBACK TO SAVEPOINT), commits the good work
-- (COMMIT), then a cashier's payment is cancelled (full ROLLBACK), and finally
-- a two-payment unit of work fails half-way and is undone as a whole.
--
-- Key facts to explain:
--  * A transaction starts with the first DML and ends with COMMIT or ROLLBACK.
--  * Until COMMIT, changes are visible ONLY to this session (other sessions
--    see the last committed data — Oracle "read committed" isolation).
--  * SAVEPOINT marks a point inside the transaction; ROLLBACK TO SAVEPOINT
--    undoes only the work after it and the transaction stays open.
--  * If one statement fails, Oracle rolls back just that statement
--    (statement-level atomicity); earlier work in the transaction is kept.
--------------------------------------------------------------------------------
SET SERVEROUTPUT ON SIZE UNLIMITED
SET FEEDBACK ON
SET LINESIZE 160
SET PAGESIZE 50
COLUMN student_code FORMAT A10
COLUMN course_code  FORMAT A8
COLUMN status       FORMAT A10
WHENEVER SQLERROR CONTINUE

VARIABLE v_student_id   NUMBER
VARIABLE v_student_code VARCHAR2(10)
VARIABLE v_enr          NUMBER
VARIABLE v_enr_wrong    NUMBER
VARIABLE v_created      NUMBER
VARIABLE v_pay_id       NUMBER
VARIABLE v_pay_status   VARCHAR2(10)

PROMPT
PROMPT ===== STEP 0: reset — remove the demo student from a previous run (then COMMIT)
DECLARE
  v_id students.student_id%TYPE;
BEGIN
  SELECT student_id INTO v_id FROM students WHERE national_id = '30605120101284';
  DELETE FROM payments   WHERE fee_id IN (SELECT fee_id FROM student_fees WHERE student_id = v_id);
  DELETE FROM student_fees WHERE student_id = v_id;
  DELETE FROM grades     WHERE enrollment_id IN (SELECT enrollment_id FROM enrollments WHERE student_id = v_id);
  DELETE FROM attendance WHERE enrollment_id IN (SELECT enrollment_id FROM enrollments WHERE student_id = v_id);
  DELETE FROM enrollments WHERE student_id = v_id;
  DELETE FROM students   WHERE student_id = v_id;
  COMMIT;
  DBMS_OUTPUT.PUT_LINE('Previous demo student removed.');
EXCEPTION
  WHEN NO_DATA_FOUND THEN DBMS_OUTPUT.PUT_LINE('Nothing to reset.');
END;
/

PROMPT
PROMPT ===== STEP 1: register a new student (transaction begins)
BEGIN
  sp_register_student('Laila', 'Abdelmoneim', '30605120101284', 'F', DATE '2006-05-12',
                      'laila.abdelmoneim@std.ums.edu.eg', '01012345678', 'CS', 2026,
                      :v_student_id, :v_student_code);
END;
/
SAVEPOINT sp_student_created;
PROMPT SAVEPOINT sp_student_created

PROMPT
PROMPT ===== STEP 2: enroll her in CS311 (correct course)
EXEC pkg_enrollment.enroll_student(:v_student_code, 'CS311', '2026-FALL', 1, :v_enr)
SAVEPOINT sp_enrolled;
PROMPT SAVEPOINT sp_enrolled

PROMPT
PROMPT ===== STEP 3: MISTAKE — the registrar also enrolls her in MTH201
EXEC pkg_enrollment.enroll_student(:v_student_code, 'MTH201', '2026-FALL', 1, :v_enr_wrong)
PROMPT Enrollments of the new student inside this (uncommitted) transaction:
SELECT s.student_code, c.course_code, e.status
  FROM enrollments e JOIN students s ON s.student_id = e.student_id
  JOIN course_offerings o ON o.offering_id = e.offering_id
  JOIN courses c ON c.course_id = o.course_id
 WHERE s.student_id = :v_student_id ORDER BY c.course_code;

PROMPT
PROMPT ===== STEP 4: ROLLBACK TO SAVEPOINT sp_enrolled — undo ONLY the mistake
ROLLBACK TO SAVEPOINT sp_enrolled;
PROMPT Expected: student still exists, only CS311 remains:
SELECT s.student_code, c.course_code, e.status
  FROM enrollments e JOIN students s ON s.student_id = e.student_id
  JOIN course_offerings o ON o.offering_id = e.offering_id
  JOIN courses c ON c.course_id = o.course_id
 WHERE s.student_id = :v_student_id ORDER BY c.course_code;

PROMPT
PROMPT ===== STEP 5: issue her tuition invoice, then COMMIT (make it permanent)
EXEC sp_generate_semester_fees('2026-FALL', :v_created)
COMMIT;
PROMPT COMMIT done. Verify persisted data (any other session can now see this):
SELECT student_code, semester_code, total_amount, amount_paid, balance, status
  FROM v_fee_status WHERE student_code = :v_student_code;

PROMPT
PROMPT ===== STEP 6: full ROLLBACK — a cashier records a payment, then it is cancelled
EXEC pkg_finance.record_payment(:v_student_code, '2026-FALL', 4200, 'CASH', 'DEMO-TX-0001', :v_pay_id, :v_pay_status)
PRINT v_pay_status
PROMPT Inside the transaction the invoice already shows the payment:
SELECT student_code, total_amount, amount_paid, balance, status
  FROM v_fee_status WHERE student_code = :v_student_code;
ROLLBACK;
PROMPT ROLLBACK done. Expected: no payment row, invoice back to UNPAID:
SELECT COUNT(*) AS demo_payments FROM payments WHERE reference_no = 'DEMO-TX-0001';
SELECT student_code, total_amount, amount_paid, balance, status
  FROM v_fee_status WHERE student_code = :v_student_code;

PROMPT
PROMPT ===== STEP 7: data consistency — a 2-installment unit of work must be all-or-nothing
DECLARE
  v_id     payments.payment_id%TYPE;
  v_status student_fees.status%TYPE;
BEGIN
  SAVEPOINT sp_before_installments;
  pkg_finance.record_payment(:v_student_code, '2026-FALL', 3000, 'CARD', 'DEMO-TX-0002', v_id, v_status);
  DBMS_OUTPUT.PUT_LINE('Installment 1 accepted, status now ' || v_status);
  -- Installment 2 is wrong (far more than the balance) -> trigger raises -20014
  pkg_finance.record_payment(:v_student_code, '2026-FALL', 999999, 'CARD', 'DEMO-TX-0003', v_id, v_status);
  COMMIT;
EXCEPTION
  WHEN ums_errors.e_invalid_payment THEN
    ROLLBACK TO SAVEPOINT sp_before_installments;
    DBMS_OUTPUT.PUT_LINE('Installment 2 rejected: ' || SQLERRM);
    DBMS_OUTPUT.PUT_LINE('ROLLBACK TO sp_before_installments -> installment 1 undone too (all-or-nothing).');
END;
/
PROMPT Expected: amount_paid = 0, status UNPAID — invoice and payments still agree:
SELECT f.status, f.amount_paid,
       (SELECT NVL(SUM(p.amount), 0) FROM payments p WHERE p.fee_id = f.fee_id) AS sum_of_payments
  FROM student_fees f JOIN students s ON s.student_id = f.student_id
 WHERE s.student_code = :v_student_code;
ROLLBACK;

PROMPT
PROMPT Transaction demo finished. Committed result: student + CS311 enrollment + UNPAID invoice.
