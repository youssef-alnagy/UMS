--------------------------------------------------------------------------------
-- 11_concurrency_session_a.sql — CONCURRENCY DEMO, SESSION A
-- RUN AS : UMS, in TERMINAL 1, at the same time as 12_concurrency_session_b.sql
--          in TERMINAL 2. Follow the >>> prompts (press ENTER when told).
--          Interactive:  ./scripts/concurrency_session.sh A
--
-- Scenario: "the last seat". Offering IS321 (2026-FALL) has capacity 10 and
-- 9 students. Two registrars try to give the last seat to two different
-- students at the same moment.
--   Session A registers 20230003 (Seif Fahmy)
--   Session B registers 20240003 (Habiba Mansour)
--
-- PART 1 (problem)  check-then-insert WITHOUT locking -> both succeed ->
--                   11 students in a 10-seat course (inconsistent data).
-- PART 2 (solution) pkg_enrollment.enroll_student locks the offering row
--                   with SELECT ... FOR UPDATE -> B waits for A -> after A
--                   commits, B re-reads the seat count and is rejected.
--------------------------------------------------------------------------------
SET SERVEROUTPUT ON SIZE UNLIMITED
SET FEEDBACK OFF
SET LINESIZE 150
SET PAGESIZE 50
SET VERIFY OFF
COLUMN course_code     FORMAT A8
COLUMN semester_code   FORMAT A10
COLUMN status          FORMAT A8
COLUMN event           FORMAT A32
COLUMN waiting_session FORMAT A16
WHENEVER SQLERROR CONTINUE
VARIABLE v_enr NUMBER

PROMPT
PROMPT ################################ SESSION A ################################
SELECT 'Session A SID = ' || SYS_CONTEXT('USERENV', 'SID') AS who FROM dual;

PROMPT === Reset: remove both demo students from IS321 (makes the demo repeatable)
DELETE FROM enrollments
 WHERE offering_id = (SELECT o.offering_id FROM course_offerings o
                        JOIN courses c ON c.course_id = o.course_id
                        JOIN semesters t ON t.semester_id = o.semester_id
                       WHERE c.course_code = 'IS321' AND t.semester_code = '2026-FALL')
   AND student_id IN (SELECT student_id FROM students WHERE student_code IN ('20230003', '20240003'));
COMMIT;
SELECT course_code, semester_code, capacity, enrolled, seats_left, status
  FROM v_offering_overview WHERE course_code = 'IS321' AND semester_code = '2026-FALL';

PROMPT
PROMPT ======== PART 1 — THE PROBLEM: check-then-insert with no lock ========
DECLARE
  v_off   course_offerings.offering_id%TYPE;
  v_seats NUMBER;
BEGIN
  SELECT offering_id INTO v_off FROM v_offering_overview
   WHERE course_code = 'IS321' AND semester_code = '2026-FALL';
  v_seats := pkg_enrollment.seats_left(v_off);              -- 1) read
  DBMS_OUTPUT.PUT_LINE('A sees seats_left = ' || v_seats);
  IF v_seats > 0 THEN                                         -- 2) decide
    INSERT INTO enrollments (student_id, offering_id, status)  -- 3) write
    VALUES ((SELECT student_id FROM students WHERE student_code = '20230003'), v_off, 'ENROLLED');
    DBMS_OUTPUT.PUT_LINE('A inserted 20230003 (NOT committed yet)');
  END IF;
END;
/
PAUSE >>> [A1] Now run PART 1 in SESSION B. When B prints "B COMMITTED", press ENTER here.
COMMIT;
PROMPT A COMMITTED. Result after both sessions committed:
SELECT course_code, semester_code, capacity, enrolled, seats_left
  FROM v_offering_overview WHERE course_code = 'IS321' AND semester_code = '2026-FALL';
PROMPT ^^^ enrolled > capacity: OVERBOOKED. Each session only saw COMMITTED data,
PROMPT     so both saw 1 free seat and both inserted (a "race condition").
PROMPT
PROMPT === Repair the damage before PART 2 (remove both demo enrollments)
DELETE FROM enrollments
 WHERE offering_id = (SELECT offering_id FROM v_offering_overview
                       WHERE course_code = 'IS321' AND semester_code = '2026-FALL')
   AND student_id IN (SELECT student_id FROM students WHERE student_code IN ('20230003', '20240003'));
COMMIT;

PROMPT
PROMPT ======== PART 2 — THE SOLUTION: pkg_enrollment (SELECT ... FOR UPDATE) ========
EXEC pkg_enrollment.enroll_student('20230003', 'IS321', '2026-FALL', 1, :v_enr)
PROMPT A enrolled 20230003 and HOLDS A ROW LOCK on the IS321 offering (not committed).
PAUSE >>> [A2] Now run PART 2 in SESSION B (B will seem to HANG: it waits for A). Then press ENTER here.
PROMPT Sessions currently blocked by another session (seen from A):
SELECT sid || ' (session B)' AS waiting_session, blocking_session AS blocked_by_sid,
       event, seconds_in_wait
  FROM v$session
 WHERE username = 'UMS' AND blocking_session IS NOT NULL;
COMMIT;
PROMPT A COMMITTED -> lock released. Look at SESSION B: it continues and is REJECTED.
PAUSE >>> [A3] When SESSION B has finished, press ENTER to show the final state and reset.
SELECT course_code, semester_code, capacity, enrolled, seats_left
  FROM v_offering_overview WHERE course_code = 'IS321' AND semester_code = '2026-FALL';
PROMPT ^^^ enrolled = capacity: consistent. The lock serialized the two registrations.

PROMPT === Reset for the next run (remove 20230003 from IS321 again)
DELETE FROM enrollments
 WHERE offering_id = (SELECT offering_id FROM v_offering_overview
                       WHERE course_code = 'IS321' AND semester_code = '2026-FALL')
   AND student_id IN (SELECT student_id FROM students WHERE student_code IN ('20230003', '20240003'));
COMMIT;
PROMPT ############################ SESSION A DONE #############################
