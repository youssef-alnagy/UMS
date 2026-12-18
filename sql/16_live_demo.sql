--------------------------------------------------------------------------------
-- 16_live_demo.sql — the practical-exam walkthrough (brief section 9)
-- RUN AS : UMS. Best run one numbered block at a time in VS Code
-- (SQL Developer extension: select a block -> Run Statement / Run Script),
-- or all at once:  ./scripts/sql.sh sql/16_live_demo.sql
-- Demo 15-17 (transactions) -> 10_transactions_demo.sql
-- Demo 18 (concurrency)     -> 11/12_concurrency_session_*.sql (two terminals)
-- Demo 19 (backup/recovery) -> scripts/test_recovery_*.sh
-- Changes made here are ROLLED BACK at the end, so the demo can be repeated.
--------------------------------------------------------------------------------
SET SERVEROUTPUT ON SIZE UNLIMITED
SET FEEDBACK OFF
SET LINESIZE 200
SET PAGESIZE 60
SET VERIFY OFF
WHENEVER SQLERROR CONTINUE
COLUMN student_code   FORMAT A10
COLUMN student_name   FORMAT A24
COLUMN course_code    FORMAT A8
COLUMN course_title   FORMAT A34
COLUMN semester_code  FORMAT A11
COLUMN instructor_name FORMAT A22
COLUMN status         FORMAT A10
COLUMN letter_grade   FORMAT A6
COLUMN outcome        FORMAT A11
VARIABLE v_enr NUMBER

PROMPT
PROMPT ===== DEMO 1: every table and its exact row count =====
@@15_row_counts.sql

PROMPT
PROMPT ===== DEMO 2: key relationships (see docs/ERD.png): faculty -> department -> student
SELECT faculty_code, dept_code, COUNT(*) AS students
  FROM v_student_directory GROUP BY faculty_code, dept_code ORDER BY 1, 2;
PROMPT Course catalogue vs. offerings (a course offered in several semesters):
SELECT course_code, semester_code, section_no, instructor_name, capacity, enrolled, seats_left, status
  FROM v_offering_overview WHERE course_code IN ('CS201', 'CS301', 'MTH201') ORDER BY course_code, semester_code;

PROMPT
PROMPT ===== DEMO 3: register a student in a course (successful) =====
SELECT course_code, capacity, enrolled, seats_left FROM v_offering_overview
 WHERE course_code = 'CS311' AND semester_code = '2026-FALL';
EXEC pkg_enrollment.enroll_student('20230001', 'CS311', '2026-FALL', 1, :v_enr)
PRINT v_enr
SELECT course_code, capacity, enrolled, seats_left FROM v_offering_overview
 WHERE course_code = 'CS311' AND semester_code = '2026-FALL';

PROMPT
PROMPT ===== DEMO 4: duplicate enrollment is rejected =====
EXEC pkg_enrollment.enroll_student('20230001', 'CS311', '2026-FALL', 1, :v_enr)
PROMPT ... and even a raw INSERT is stopped by the UNIQUE constraint:
INSERT INTO enrollments (student_id, offering_id)
SELECT student_id, offering_id FROM enrollments WHERE enrollment_id = :v_enr;

PROMPT
PROMPT ===== DEMO 5: course capacity validation (AI321 is full) =====
SELECT course_code, capacity, enrolled, seats_left FROM v_offering_overview
 WHERE course_code = 'AI321' AND semester_code = '2026-FALL';
EXEC pkg_enrollment.enroll_student('20240003', 'AI321', '2026-FALL', 1, :v_enr)

PROMPT
PROMPT ===== DEMO 6: record attendance, then reject a duplicate for the same session =====
VARIABLE v_ses NUMBER
DECLARE
  v_sch  schedules.schedule_id%TYPE;
  v_date DATE;
BEGIN
  -- a new week-9 lecture of CS311, one week after the last one
  -- (the trigger checks the weekday and the semester dates)
  SELECT sc.schedule_id, MAX(cs.session_date) + 7 INTO v_sch, v_date
    FROM schedules sc JOIN class_sessions cs ON cs.schedule_id = sc.schedule_id
    JOIN v_offering_overview v ON v.offering_id = sc.offering_id
   WHERE v.course_code = 'CS311' AND v.semester_code = '2026-FALL' AND sc.session_type = 'LECTURE'
   GROUP BY sc.schedule_id;
  INSERT INTO class_sessions (schedule_id, session_date, topic)
  VALUES (v_sch, v_date, 'Week 9: Deadlocks')
  RETURNING session_id INTO :v_ses;
  DBMS_OUTPUT.PUT_LINE('New session ' || :v_ses || ' on ' || TO_CHAR(v_date, 'YYYY-MM-DD'));
END;
/
EXEC pkg_academic.record_attendance(:v_ses, '20230006', 'PRESENT')
EXEC pkg_academic.record_attendance(:v_ses, '20230006', 'ABSENT')
SELECT student_code, course_code, sessions_recorded, present, late, absent, absence_pct, barred
  FROM v_attendance_summary WHERE course_code = 'CS311' AND semester_code = '2026-FALL'
 ORDER BY absence_pct DESC FETCH FIRST 5 ROWS ONLY;

PROMPT
PROMPT ===== DEMO 7: enter grades -> letter grade, result and GPA =====
SELECT student_code, course_code, coursework_mark, midterm_mark, final_mark, total_mark, letter_grade, outcome
  FROM v_student_results WHERE student_code = '20230002' AND semester_code = '2026-FALL';
BEGIN
  FOR r IN (SELECT e.enrollment_id FROM enrollments e JOIN students s ON s.student_id = e.student_id
              JOIN course_offerings o ON o.offering_id = e.offering_id
              JOIN semesters t ON t.semester_id = o.semester_id
             WHERE s.student_code = '20230002' AND t.semester_code = '2026-FALL' AND e.status = 'ENROLLED') LOOP
    pkg_academic.record_grade(r.enrollment_id, p_final => 41);
  END LOOP;
END;
/
SELECT student_code, course_code, coursework_mark, midterm_mark, final_mark, total_mark, letter_grade, outcome
  FROM v_student_results WHERE student_code = '20230002' AND semester_code = '2026-FALL';
PROMPT Published results and GPA of a student with history:
EXEC sp_print_transcript('20240001')
SELECT student_code, student_name, cumulative_gpa, credits_earned FROM v_student_gpa
 ORDER BY cumulative_gpa DESC NULLS LAST FETCH FIRST 5 ROWS ONLY;

PROMPT
PROMPT ===== DEMO 8: fully paid, partially paid and unpaid students (2026-FALL) =====
COLUMN total_amount FORMAT 999,990.00
COLUMN amount_paid  FORMAT 999,990.00
COLUMN balance      FORMAT 999,990.00
SELECT student_code, student_name, total_amount, amount_paid, balance, status, payments_count
  FROM v_fee_status WHERE semester_code = '2026-FALL' AND student_code IN ('20230001', '20230002', '20250002')
 ORDER BY status;
SELECT status, COUNT(*) AS invoices, SUM(balance) AS outstanding_egp
  FROM v_fee_status WHERE semester_code = '2026-FALL' GROUP BY status;

PROMPT
PROMPT ===== DEMO 9: a PROCEDURE (sp_register_student) =====
VARIABLE v_sid NUMBER
VARIABLE v_code VARCHAR2(10)
EXEC sp_register_student('Nour', 'Elhoda', '30610100102246', 'F', DATE '2006-10-10', 'nour.elhoda@std.ums.edu.eg', '01100000000', 'AI', 2026, :v_sid, :v_code)
SELECT student_code, student_name, dept_code, status FROM v_student_directory WHERE student_id = :v_sid;

PROMPT
PROMPT ===== DEMO 10: a FUNCTION (fn_student_gpa, fn_absence_pct, fn_fee_balance) =====
SELECT s.student_code,
       fn_student_gpa(s.student_id)          AS cumulative_gpa,
       fn_student_gpa(s.student_id, 2)       AS gpa_2026_spring,
       fn_fee_balance(s.student_id, 3)       AS balance_2026_fall
  FROM students s WHERE s.student_code IN ('20230001', '20240001', '20250002');

PROMPT
PROMPT ===== DEMO 11: an EXPLICIT CURSOR (exam-bar report, transcript) =====
EXEC sp_report_exam_bar('2026-FALL')

PROMPT
PROMPT ===== DEMO 12: a TRIGGER firing =====
PROMPT (a) payment trigger updates the invoice and its status automatically:
SELECT student_code, amount_paid, balance, status FROM v_fee_status
 WHERE student_code = '20250002' AND semester_code = '2026-FALL';
INSERT INTO payments (fee_id, amount, payment_date, method, reference_no)
SELECT fee_id, 2000, SYSDATE, 'FAWRY', 'DEMO-TRG-0001' FROM v_fee_status
 WHERE student_code = '20250002' AND semester_code = '2026-FALL';
SELECT student_code, amount_paid, balance, status FROM v_fee_status
 WHERE student_code = '20250002' AND semester_code = '2026-FALL';
PROMPT (b) audit trigger records a grade change:
SELECT grade_id, action, old_total, new_total, old_letter, new_letter, changed_by
  FROM grade_audit ORDER BY audit_id DESC FETCH FIRST 3 ROWS ONLY;

PROMPT
PROMPT ===== DEMO 13: PACKAGE procedure and function =====
VARIABLE v_pay NUMBER
VARIABLE v_st VARCHAR2(10)
EXEC pkg_finance.record_payment('20230002', '2026-FALL', 1500, 'INSTAPAY', 'DEMO-PKG-0001', :v_pay, :v_st)
PRINT v_st
SELECT pkg_finance.payment_status('20230002', '2026-FALL') AS status,
       pkg_academic.semester_gpa('20240001')                AS gpa,
       pkg_enrollment.seats_left(o.offering_id)             AS seats_left_is321
  FROM v_offering_overview o WHERE o.course_code = 'IS321' AND o.semester_code = '2026-FALL';

PROMPT
PROMPT ===== DEMO 14: EXCEPTION HANDLING for invalid operations =====
DECLARE
  v_id NUMBER; v_st VARCHAR2(10);
BEGIN
  pkg_finance.record_payment('20230001', '2026-FALL', 50000, 'CASH', 'DEMO-EXC-0001', v_id, v_st);
EXCEPTION
  WHEN ums_errors.e_invalid_payment THEN
    DBMS_OUTPUT.PUT_LINE('Handled named exception e_invalid_payment: ' || SQLERRM);
END;
/
DECLARE
  v_enr NUMBER;
BEGIN
  pkg_enrollment.enroll_student('20240006', 'CS311', '2026-FALL', 1, v_enr);
EXCEPTION
  WHEN ums_errors.e_student_not_active THEN
    DBMS_OUTPUT.PUT_LINE('Handled e_student_not_active: ' || SQLERRM);
  WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('Unexpected error ' || SQLCODE || ': ' || SQLERRM);
END;
/
DECLARE
  v_enr enrollments.enrollment_id%TYPE;
BEGIN
  -- 20250002 missed 3 of 8 CS311 lectures (37.5% > 25%): barred from the final exam
  SELECT e.enrollment_id INTO v_enr
    FROM enrollments e JOIN students s ON s.student_id = e.student_id
    JOIN v_offering_overview o ON o.offering_id = e.offering_id
   WHERE s.student_code = '20250002' AND o.course_code = 'CS311' AND o.semester_code = '2026-FALL';
  DBMS_OUTPUT.PUT_LINE('Absence of 20250002 in CS311: ' || fn_absence_pct(v_enr) || '%');
  pkg_academic.record_grade(v_enr, p_final => 40);
EXCEPTION
  WHEN ums_errors.e_barred_from_exam THEN
    DBMS_OUTPUT.PUT_LINE('Handled e_barred_from_exam: ' || SQLERRM);
END;
/

PROMPT
PROMPT ===== Undo every demo change (ROLLBACK) so the demo can be repeated =====
ROLLBACK;
PROMPT Demo finished. Next: 10_transactions_demo.sql, concurrency (two terminals), backup/recovery scripts.
