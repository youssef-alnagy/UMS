--------------------------------------------------------------------------------
-- 12_concurrency_session_b.sql — CONCURRENCY DEMO, SESSION B
-- RUN AS : UMS, in TERMINAL 2 (start it after session A is waiting at [A1]).
--          Interactive:  ./scripts/concurrency_session.sh B
-- See 11_concurrency_session_a.sql for the full scenario description.
--------------------------------------------------------------------------------
SET SERVEROUTPUT ON SIZE UNLIMITED
SET FEEDBACK OFF
SET LINESIZE 150
SET PAGESIZE 50
SET VERIFY OFF
COLUMN course_code   FORMAT A8
COLUMN semester_code FORMAT A10
WHENEVER SQLERROR CONTINUE

PROMPT
PROMPT ################################ SESSION B ################################
SELECT 'Session B SID = ' || SYS_CONTEXT('USERENV', 'SID') AS who FROM dual;
PAUSE >>> [B0] Press ENTER when SESSION A shows prompt [A1].

PROMPT ======== PART 1 — THE PROBLEM: check-then-insert with no lock ========
DECLARE
  v_off   course_offerings.offering_id%TYPE;
  v_seats NUMBER;
BEGIN
  SELECT offering_id INTO v_off FROM v_offering_overview
   WHERE course_code = 'IS321' AND semester_code = '2026-FALL';
  v_seats := pkg_enrollment.seats_left(v_off);
  -- A's uncommitted insert is invisible here, so B also sees 1 free seat
  DBMS_OUTPUT.PUT_LINE('B sees seats_left = ' || v_seats);
  IF v_seats > 0 THEN
    INSERT INTO enrollments (student_id, offering_id, status)
    VALUES ((SELECT student_id FROM students WHERE student_code = '20240003'), v_off, 'ENROLLED');
    COMMIT;
    DBMS_OUTPUT.PUT_LINE('B inserted 20240003 and B COMMITTED');
  END IF;
END;
/
PAUSE >>> [B1] Go to SESSION A and press ENTER there. When A shows prompt [A2], press ENTER here.

PROMPT ======== PART 2 — THE SOLUTION: pkg_enrollment (SELECT ... FOR UPDATE) ========
DECLARE
  v_enr   enrollments.enrollment_id%TYPE;
  v_start TIMESTAMP := SYSTIMESTAMP;
BEGIN
  DBMS_OUTPUT.PUT_LINE('B calls enroll_student at ' || TO_CHAR(v_start, 'HH24:MI:SS.FF2') ||
                       ' (will wait while A holds the lock)');
  pkg_enrollment.enroll_student('20240003', 'IS321', '2026-FALL', 1, v_enr);
  COMMIT;
  DBMS_OUTPUT.PUT_LINE('B enrolled 20240003 (enrollment ' || v_enr || ')');
EXCEPTION
  WHEN ums_errors.e_offering_full THEN
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('B resumed at ' || TO_CHAR(SYSTIMESTAMP, 'HH24:MI:SS.FF2') ||
                         ' after waiting ' ||
                         TO_CHAR(EXTRACT(SECOND FROM (SYSTIMESTAMP - v_start)) +
                                 60 * EXTRACT(MINUTE FROM (SYSTIMESTAMP - v_start)), 'FM9990.0') ||
                         ' s for A''s lock');
    DBMS_OUTPUT.PUT_LINE('B REJECTED as expected: ' || SQLERRM);
END;
/
SELECT course_code, semester_code, capacity, enrolled, seats_left
  FROM v_offering_overview WHERE course_code = 'IS321' AND semester_code = '2026-FALL';
PROMPT >>> Go back to SESSION A and press ENTER at prompt [A3].
PROMPT ############################ SESSION B DONE #############################
