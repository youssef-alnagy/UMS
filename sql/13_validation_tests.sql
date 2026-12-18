--------------------------------------------------------------------------------
-- 13_validation_tests.sql — automated positive & negative tests
-- RUN AS : UMS     (./scripts/run_tests.sh saves output to evidence/03_validation_tests.log)
--
-- * Section G checks the integrity of the seeded data (must hold before any test).
-- * Sections A-F exercise constraints, triggers, procedures, functions,
--   packages and exception handling. Negative tests PASS only when the
--   expected error code is raised.
-- * Everything runs in ONE transaction that is ROLLED BACK at the end, so the
--   demo data is left exactly as it was. The small test-helper package UT is
--   created at the start and dropped at the end (test scaffolding only).
-- Output lines start with PASS or FAIL; a summary is printed at the end.
--------------------------------------------------------------------------------
SET SERVEROUTPUT ON SIZE UNLIMITED
SET FEEDBACK OFF
SET LINESIZE 220
SET VERIFY OFF
WHENEVER SQLERROR CONTINUE

------------------------------------------------------------------ test helpers
CREATE OR REPLACE PACKAGE ut IS
  PROCEDURE result (p_test VARCHAR2, p_ok BOOLEAN, p_detail VARCHAR2 DEFAULT NULL);
  PROCEDURE expect_error (p_test VARCHAR2, p_expected NUMBER, p_got NUMBER, p_msg VARCHAR2);
  PROCEDURE no_error (p_test VARCHAR2);
  PROCEDURE summary;
  -- enrollment_id of a student in a course offering (by codes)
  FUNCTION enr (p_student VARCHAR2, p_course VARCHAR2, p_sem VARCHAR2) RETURN NUMBER;
END ut;
/
CREATE OR REPLACE PACKAGE BODY ut IS
  g_pass PLS_INTEGER := 0;
  g_fail PLS_INTEGER := 0;
  PROCEDURE result (p_test VARCHAR2, p_ok BOOLEAN, p_detail VARCHAR2 DEFAULT NULL) IS
  BEGIN
    IF p_ok THEN g_pass := g_pass + 1; ELSE g_fail := g_fail + 1; END IF;
    DBMS_OUTPUT.PUT_LINE(CASE WHEN p_ok THEN 'PASS ' ELSE 'FAIL ' END || RPAD(p_test, 62) ||
                         CASE WHEN p_detail IS NOT NULL THEN ' | ' || SUBSTR(p_detail, 1, 130) END);
  END;
  PROCEDURE expect_error (p_test VARCHAR2, p_expected NUMBER, p_got NUMBER, p_msg VARCHAR2) IS
  BEGIN
    result(p_test, p_got = p_expected,
           CASE WHEN p_got = p_expected THEN 'got ' ELSE 'expected ' || p_expected || ', got ' END ||
           REPLACE(p_msg, CHR(10), ' '));
  END;
  PROCEDURE no_error (p_test VARCHAR2) IS
  BEGIN
    result(p_test, FALSE, 'expected an error but the operation succeeded');
  END;
  PROCEDURE summary IS
  BEGIN
    DBMS_OUTPUT.PUT_LINE(RPAD('=', 80, '='));
    DBMS_OUTPUT.PUT_LINE('TEST SUMMARY: ' || g_pass || ' passed, ' || g_fail || ' failed, ' ||
                         (g_pass + g_fail) || ' total');
    DBMS_OUTPUT.PUT_LINE(RPAD('=', 80, '='));
  END;
  FUNCTION enr (p_student VARCHAR2, p_course VARCHAR2, p_sem VARCHAR2) RETURN NUMBER IS
    v NUMBER;
  BEGIN
    SELECT e.enrollment_id INTO v
      FROM enrollments e
      JOIN students s ON s.student_id = e.student_id
      JOIN course_offerings o ON o.offering_id = e.offering_id
      JOIN courses c ON c.course_id = o.course_id
      JOIN semesters t ON t.semester_id = o.semester_id
     WHERE s.student_code = p_student AND c.course_code = p_course AND t.semester_code = p_sem;
    RETURN v;
  END;
END ut;
/

PROMPT
PROMPT ================= G. DATA INTEGRITY OF THE SEEDED DATABASE =================
DECLARE
  n NUMBER;
BEGIN
  SELECT COUNT(*) INTO n FROM user_objects WHERE status <> 'VALID' AND object_name <> 'UT';
  ut.result('G01 all PL/SQL objects and views are VALID', n = 0, n || ' invalid');

  SELECT COUNT(*) INTO n FROM v_offering_overview WHERE enrolled > capacity;
  ut.result('G02 no offering is over capacity', n = 0, n || ' over capacity');

  SELECT COUNT(*) INTO n FROM student_fees f
   WHERE f.amount_paid <> (SELECT NVL(SUM(p.amount), 0) FROM payments p WHERE p.fee_id = f.fee_id);
  ut.result('G03 amount_paid = SUM(payments) for every invoice', n = 0, n || ' mismatches');

  SELECT COUNT(*) INTO n FROM student_fees
   WHERE status <> CASE WHEN amount_paid >= total_amount THEN 'PAID'
                        WHEN amount_paid > 0 THEN 'PARTIAL' ELSE 'UNPAID' END;
  ut.result('G04 fee status agrees with amounts', n = 0, n || ' inconsistent');

  SELECT COUNT(*) INTO n
    FROM schedules a JOIN schedules b ON b.classroom_id = a.classroom_id
     AND b.day_of_week = a.day_of_week AND b.schedule_id > a.schedule_id
     AND a.start_time < b.end_time AND b.start_time < a.end_time
    JOIN course_offerings oa ON oa.offering_id = a.offering_id
    JOIN course_offerings ob ON ob.offering_id = b.offering_id AND ob.semester_id = oa.semester_id;
  ut.result('G05 no classroom double-booking', n = 0, n || ' clashes');

  SELECT COUNT(*) INTO n
    FROM schedules a JOIN schedules b ON b.day_of_week = a.day_of_week
     AND b.schedule_id > a.schedule_id AND a.start_time < b.end_time AND b.start_time < a.end_time
    JOIN course_offerings oa ON oa.offering_id = a.offering_id
    JOIN course_offerings ob ON ob.offering_id = b.offering_id
     AND ob.semester_id = oa.semester_id AND ob.instructor_id = oa.instructor_id;
  ut.result('G06 no instructor double-booking', n = 0, n || ' clashes');

  SELECT COUNT(*) INTO n
    FROM attendance a JOIN class_sessions cs ON cs.session_id = a.session_id
    JOIN schedules sc ON sc.schedule_id = cs.schedule_id
    JOIN enrollments e ON e.enrollment_id = a.enrollment_id
   WHERE e.offering_id <> sc.offering_id OR cs.status <> 'HELD';
  ut.result('G07 attendance only for own course, only held sessions', n = 0, n || ' bad rows');

  SELECT COUNT(*) INTO n
    FROM class_sessions cs JOIN schedules sc ON sc.schedule_id = cs.schedule_id
    JOIN course_offerings o ON o.offering_id = sc.offering_id
    JOIN semesters t ON t.semester_id = o.semester_id
   WHERE TO_CHAR(cs.session_date, 'DY', 'NLS_DATE_LANGUAGE=ENGLISH') <> sc.day_of_week
      OR cs.session_date NOT BETWEEN t.start_date AND t.end_date;
  ut.result('G08 session dates match weekday and semester', n = 0, n || ' bad sessions');

  SELECT COUNT(*) INTO n FROM grades
   WHERE DECODE(letter_grade, fn_letter_grade(total_mark), 1, 0) = 0
      OR DECODE(grade_points, fn_grade_points(letter_grade), 1, 0) = 0;
  ut.result('G09 letter grade/points agree with the grade scale', n = 0, n || ' mismatches');

  SELECT COUNT(*) INTO n FROM student_fees f
   WHERE f.tuition_amount <>
         (SELECT SUM(c.credit_hours) * fa.credit_hour_fee
            FROM enrollments e
            JOIN course_offerings o ON o.offering_id = e.offering_id AND o.semester_id = f.semester_id
            JOIN courses c ON c.course_id = o.course_id
            JOIN students s ON s.student_id = e.student_id
            JOIN departments d ON d.department_id = s.department_id
            JOIN faculties fa ON fa.faculty_id = d.faculty_id
           WHERE e.student_id = f.student_id AND e.status <> 'DROPPED'
           GROUP BY fa.credit_hour_fee);
  ut.result('G10 tuition = credit hours x faculty rate', n = 0, n || ' wrong invoices');

  SELECT COUNT(*) INTO n FROM grades g JOIN enrollments e ON e.enrollment_id = g.enrollment_id
   WHERE e.status = 'DROPPED';
  ut.result('G11 dropped enrollments have no grades', n = 0, n || ' rows');

  SELECT COUNT(*) INTO n FROM (
    SELECT 1 FROM students HAVING COUNT(*) >= 30 UNION ALL
    SELECT 1 FROM instructors HAVING COUNT(*) >= 30 UNION ALL
    SELECT 1 FROM courses HAVING COUNT(*) >= 30 UNION ALL
    SELECT 1 FROM enrollments HAVING COUNT(*) >= 30 UNION ALL
    SELECT 1 FROM attendance HAVING COUNT(*) >= 30 UNION ALL
    SELECT 1 FROM grades HAVING COUNT(*) >= 30 UNION ALL
    SELECT 1 FROM student_fees HAVING COUNT(*) >= 30 UNION ALL
    SELECT 1 FROM payments HAVING COUNT(*) >= 30);
  ut.result('G12 brief row targets (>=30) met for 8 major tables', n = 8, n || '/8 tables');

  SELECT COUNT(DISTINCT f.status) INTO n FROM student_fees f JOIN semesters t ON t.semester_id = f.semester_id
   WHERE t.semester_code = '2026-FALL';
  ut.result('G13 current invoices include PAID, PARTIAL and UNPAID', n = 3, n || ' distinct statuses');

  SELECT COUNT(DISTINCT status) INTO n FROM attendance;
  ut.result('G14 attendance has PRESENT, ABSENT, LATE and EXCUSED', n = 4, n || ' distinct statuses');

  SELECT COUNT(*) INTO n FROM user_indexes
   WHERE index_name IN ('IX_STUDENTS_DEPARTMENT', 'IX_INSTRUCTORS_DEPARTMENT', 'IX_COURSES_DEPARTMENT',
                        'IX_OFFERINGS_SEMESTER', 'IX_OFFERINGS_INSTRUCTOR', 'IX_ENROLLMENTS_OFFERING',
                        'IX_SCHEDULES_ROOM_DAY', 'IX_ATTENDANCE_ENROLLMENT', 'IX_FEES_SEMESTER', 'IX_PAYMENTS_FEE');
  ut.result('G15 all 10 justified secondary indexes exist', n = 10, n || '/10 indexes');
END;
/

PROMPT
PROMPT ================= A. CONSTRAINTS (PK, FK, NOT NULL, UNIQUE, CHECK) =================
BEGIN
  INSERT INTO faculties (faculty_id, faculty_code, faculty_name, credit_hour_fee) VALUES (1, 'DUP', 'Dup', 1);
  ut.no_error('A01 PRIMARY KEY: duplicate faculty_id rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('A01 PRIMARY KEY: duplicate faculty_id rejected', -1, SQLCODE, SQLERRM);
END;
/
BEGIN
  INSERT INTO students (student_code, national_id, first_name, last_name, gender, date_of_birth,
                        email, department_id, admission_year)
  VALUES ('29990001', '30001010100011', 'Test', 'Student', 'M', DATE '2005-01-01',
          'fk.test@std.ums.edu.eg', 999, 2026);
  ut.no_error('A02 FOREIGN KEY: unknown department rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('A02 FOREIGN KEY: unknown department rejected', -2291, SQLCODE, SQLERRM);
END;
/
BEGIN
  DELETE FROM departments WHERE dept_code = 'CS';
  ut.no_error('A03 FOREIGN KEY: delete department with students rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('A03 FOREIGN KEY: delete department with students rejected', -2292, SQLCODE, SQLERRM);
END;
/
BEGIN
  INSERT INTO courses (course_code, course_title, credit_hours, course_level, department_id)
  VALUES ('ZZ101', NULL, 3, 1, 1);
  ut.no_error('A04 NOT NULL: course without title rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('A04 NOT NULL: course without title rejected', -1400, SQLCODE, SQLERRM);
END;
/
BEGIN
  INSERT INTO students (student_code, national_id, first_name, last_name, gender, date_of_birth,
                        email, department_id, admission_year)
  SELECT '29990002', '30001010100022', 'Test', 'Student', 'F', DATE '2005-01-01', email, 1, 2026
    FROM students WHERE student_code = '20230001';
  ut.no_error('A05 UNIQUE: duplicate student e-mail rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('A05 UNIQUE: duplicate student e-mail rejected', -1, SQLCODE, SQLERRM);
END;
/
BEGIN
  UPDATE students SET gender = 'X' WHERE student_code = '20230001';
  ut.no_error('A06 CHECK: gender must be M/F');
EXCEPTION WHEN OTHERS THEN ut.expect_error('A06 CHECK: gender must be M/F', -2290, SQLCODE, SQLERRM);
END;
/
BEGIN
  UPDATE students SET national_id = '12345' WHERE student_code = '20230001';
  ut.no_error('A07 CHECK: national ID must be 14 digits');
EXCEPTION WHEN OTHERS THEN ut.expect_error('A07 CHECK: national ID must be 14 digits', -2290, SQLCODE, SQLERRM);
END;
/
BEGIN
  -- choose a row with low coursework+midterm so the total stays <= 100 and the
  -- CHECK constraint (not the grade-scale function) is what rejects the value
  UPDATE grades SET final_mark = 55
   WHERE grade_id = (SELECT MIN(grade_id) FROM grades
                      WHERE is_published = 'N' AND coursework_mark + midterm_mark < 40);
  ut.no_error('A08 CHECK: final mark above 50 rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('A08 CHECK: final mark above 50 rejected', -2290, SQLCODE, SQLERRM);
END;
/
BEGIN
  INSERT INTO payments (fee_id, amount, payment_date, method, reference_no)
  VALUES ((SELECT MIN(fee_id) FROM student_fees), -100, SYSDATE, 'CASH', 'T-NEG-1');
  ut.no_error('A09 CHECK: negative payment rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('A09 CHECK: negative payment rejected', -2290, SQLCODE, SQLERRM);
END;
/
BEGIN
  UPDATE schedules SET end_time = '08:00' WHERE schedule_id = (SELECT MIN(schedule_id) FROM schedules);
  ut.no_error('A10 CHECK: schedule must end after it starts');
EXCEPTION WHEN OTHERS THEN ut.expect_error('A10 CHECK: schedule must end after it starts', -2290, SQLCODE, SQLERRM);
END;
/
BEGIN
  UPDATE attendance SET status = 'LATE', minutes_late = 0
   WHERE attendance_id = (SELECT MIN(attendance_id) FROM attendance WHERE status = 'PRESENT');
  ut.no_error('A11 CHECK: LATE needs minutes_late > 0');
EXCEPTION WHEN OTHERS THEN ut.expect_error('A11 CHECK: LATE needs minutes_late > 0', -2290, SQLCODE, SQLERRM);
END;
/
BEGIN
  UPDATE semesters SET end_date = start_date - 1 WHERE semester_code = '2026-FALL';
  ut.no_error('A12 CHECK: semester end date after start date');
EXCEPTION WHEN OTHERS THEN ut.expect_error('A12 CHECK: semester end date after start date', -2290, SQLCODE, SQLERRM);
END;
/
BEGIN
  UPDATE grades SET is_published = 'Y', published_at = SYSDATE
   WHERE grade_id = (SELECT MIN(grade_id) FROM grades WHERE final_mark IS NULL);
  ut.no_error('A13 CHECK: incomplete result cannot be published');
EXCEPTION WHEN OTHERS THEN ut.expect_error('A13 CHECK: incomplete result cannot be published', -2290, SQLCODE, SQLERRM);
END;
/

PROMPT
PROMPT ================= B. REGISTRATION (pkg_enrollment) =================
DECLARE
  v_enr NUMBER; v_before NUMBER; v_after NUMBER; v_off NUMBER;
BEGIN
  SELECT offering_id, seats_left INTO v_off, v_before FROM v_offering_overview
   WHERE course_code = 'CS311' AND semester_code = '2026-FALL';
  pkg_enrollment.enroll_student('20230001', 'CS311', '2026-FALL', 1, v_enr);
  v_after := pkg_enrollment.seats_left(v_off);
  ut.result('B01 successful registration (20230001 -> CS311)', v_enr IS NOT NULL AND v_after = v_before - 1,
            'enrollment ' || v_enr || ', seats ' || v_before || ' -> ' || v_after);
EXCEPTION WHEN OTHERS THEN ut.result('B01 successful registration (20230001 -> CS311)', FALSE, SQLERRM);
END;
/
DECLARE v NUMBER;
BEGIN
  pkg_enrollment.enroll_student('20230001', 'CS311', '2026-FALL', 1, v);
  ut.no_error('B02 duplicate registration rejected (package)');
EXCEPTION WHEN OTHERS THEN ut.expect_error('B02 duplicate registration rejected (package)', -20005, SQLCODE, SQLERRM);
END;
/
DECLARE v_enr NUMBER;
BEGIN
  -- look the row up first: a function that reads ENROLLMENTS cannot be called
  -- inside an INSERT into ENROLLMENTS (ORA-04091 mutating table)
  v_enr := ut.enr('20230001', 'CS311', '2026-FALL');
  INSERT INTO enrollments (student_id, offering_id)
  SELECT e.student_id, e.offering_id FROM enrollments e WHERE e.enrollment_id = v_enr;
  ut.no_error('B03 duplicate registration rejected (UNIQUE constraint)');
EXCEPTION WHEN OTHERS THEN ut.expect_error('B03 duplicate registration rejected (UNIQUE constraint)', -1, SQLCODE, SQLERRM);
END;
/
DECLARE v NUMBER;
BEGIN
  pkg_enrollment.enroll_student('20240003', 'AI321', '2026-FALL', 1, v);
  ut.no_error('B04 full offering AI321 rejects registration');
EXCEPTION WHEN OTHERS THEN ut.expect_error('B04 full offering AI321 rejects registration', -20004, SQLCODE, SQLERRM);
END;
/
DECLARE v NUMBER;
BEGIN
  pkg_enrollment.enroll_student('20240006', 'CS311', '2026-FALL', 1, v);
  ut.no_error('B05 suspended student cannot register');
EXCEPTION WHEN OTHERS THEN ut.expect_error('B05 suspended student cannot register', -20017, SQLCODE, SQLERRM);
END;
/
DECLARE v NUMBER;
BEGIN
  pkg_enrollment.enroll_student('20230001', 'CS101', '2025-FALL', 1, v);
  ut.no_error('B06 closed past-semester offering rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('B06 closed past-semester offering rejected', -20003, SQLCODE, SQLERRM);
END;
/
DECLARE v NUMBER;
BEGIN
  pkg_enrollment.enroll_student('99999999', 'CS311', '2026-FALL', 1, v);
  ut.no_error('B07 unknown student rejected');
EXCEPTION WHEN ums_errors.e_student_not_found THEN
  ut.result('B07 unknown student rejected', TRUE, 'caught named exception ums_errors.e_student_not_found');
END;
/
DECLARE v NUMBER;
BEGIN
  pkg_enrollment.enroll_student('20230001', 'XX999', '2026-FALL', 1, v);
  ut.no_error('B08 unknown course offering rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('B08 unknown course offering rejected', -20002, SQLCODE, SQLERRM);
END;
/
DECLARE
  v NUMBER; v_hit BOOLEAN := FALSE; v_msg VARCHAR2(400);
BEGIN
  -- keep adding open courses until the 18-credit limit stops the student
  FOR o IN (SELECT c.course_code FROM v_offering_overview v JOIN courses c ON c.course_code = v.course_code
             WHERE v.semester_code = '2026-FALL' AND v.status = 'OPEN' AND v.seats_left > 0
             ORDER BY c.course_code) LOOP
    BEGIN
      pkg_enrollment.enroll_student('20230001', o.course_code, '2026-FALL', 1, v);
    EXCEPTION
      WHEN ums_errors.e_credit_limit THEN v_hit := TRUE; v_msg := SQLERRM; EXIT;
      WHEN ums_errors.e_already_enrolled THEN NULL;
    END;
  END LOOP;
  ut.result('B09 credit-hour limit (18) enforced', v_hit, v_msg);
EXCEPTION WHEN OTHERS THEN ut.result('B09 credit-hour limit (18) enforced', FALSE, SQLERRM);
END;
/
DECLARE
  v_enr NUMBER := ut.enr('20230001', 'CS311', '2026-FALL'); v_new NUMBER; v_status VARCHAR2(10);
BEGIN
  pkg_enrollment.drop_enrollment(v_enr);
  SELECT status INTO v_status FROM enrollments WHERE enrollment_id = v_enr;
  pkg_enrollment.enroll_student('20230001', 'CS311', '2026-FALL', 1, v_new);
  ut.result('B10 drop keeps history; re-registration re-activates same row',
            v_status = 'DROPPED' AND v_new = v_enr, 'enrollment ' || v_enr || ' DROPPED then ENROLLED again');
EXCEPTION WHEN OTHERS THEN ut.result('B10 drop keeps history; re-registration re-activates same row', FALSE, SQLERRM);
END;
/
BEGIN
  pkg_enrollment.drop_enrollment(-1);
  ut.no_error('B11 dropping a non-existent enrollment rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('B11 dropping a non-existent enrollment rejected', -20018, SQLCODE, SQLERRM);
END;
/
BEGIN
  -- raw INSERT bypassing the package: the statement trigger still blocks overbooking
  INSERT INTO enrollments (student_id, offering_id)
  VALUES ((SELECT student_id FROM students WHERE student_code = '20240003'),
          (SELECT offering_id FROM v_offering_overview WHERE course_code = 'AI321' AND semester_code = '2026-FALL'));
  ut.no_error('B12 trigger blocks direct INSERT into a full offering');
EXCEPTION WHEN OTHERS THEN ut.expect_error('B12 trigger blocks direct INSERT into a full offering', -20004, SQLCODE, SQLERRM);
END;
/
BEGIN
  UPDATE course_offerings SET capacity = 5
   WHERE offering_id = (SELECT offering_id FROM v_offering_overview WHERE course_code = 'AI321' AND semester_code = '2026-FALL');
  ut.no_error('B13 capacity cannot drop below enrolled count');
EXCEPTION WHEN OTHERS THEN ut.expect_error('B13 capacity cannot drop below enrolled count', -20004, SQLCODE, SQLERRM);
END;
/

PROMPT
PROMPT ================= C. TIMETABLE (trg_schedules_clash) =================
DECLARE
  s schedules%ROWTYPE; v_other NUMBER;
BEGIN
  -- an existing 2026-FALL lecture, and a DIFFERENT 2026-FALL offering taught by a different instructor
  SELECT sc.* INTO s FROM schedules sc JOIN course_offerings o ON o.offering_id = sc.offering_id
   WHERE o.semester_id = 3 AND sc.session_type = 'LECTURE' ORDER BY sc.schedule_id FETCH FIRST 1 ROW ONLY;
  SELECT o2.offering_id INTO v_other FROM course_offerings o2
   WHERE o2.semester_id = 3 AND o2.offering_id <> s.offering_id
     AND o2.instructor_id <> (SELECT instructor_id FROM course_offerings WHERE offering_id = s.offering_id)
   ORDER BY o2.capacity FETCH FIRST 1 ROW ONLY;
  INSERT INTO schedules (offering_id, classroom_id, day_of_week, start_time, end_time)
  VALUES (v_other, s.classroom_id, s.day_of_week, s.start_time, s.end_time);
  ut.no_error('C01 room double-booking rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('C01 room double-booking rejected', -20007, SQLCODE, SQLERRM);
END;
/
DECLARE
  s schedules%ROWTYPE; v_other NUMBER; v_room NUMBER;
BEGIN
  -- In the seed every current instructor teaches one offering, so we create the
  -- conflict: give a second offering the same instructor (inside a savepoint),
  -- then try to schedule it at the same time in a different, free, big-enough room.
  SAVEPOINT c02;
  SELECT sc.* INTO s FROM schedules sc JOIN course_offerings o ON o.offering_id = sc.offering_id
   WHERE o.semester_id = 3 AND sc.session_type = 'LECTURE'
   ORDER BY sc.schedule_id FETCH FIRST 1 ROW ONLY;
  SELECT o2.offering_id INTO v_other FROM course_offerings o2
   WHERE o2.semester_id = 3 AND o2.offering_id <> s.offering_id
   ORDER BY o2.capacity FETCH FIRST 1 ROW ONLY;
  UPDATE course_offerings
     SET instructor_id = (SELECT instructor_id FROM course_offerings WHERE offering_id = s.offering_id)
   WHERE offering_id = v_other;
  SELECT r.classroom_id INTO v_room FROM classrooms r
   WHERE r.capacity >= (SELECT capacity FROM course_offerings WHERE offering_id = v_other)
     AND r.classroom_id <> s.classroom_id
     AND NOT EXISTS (
         SELECT 1 FROM schedules x JOIN course_offerings ox ON ox.offering_id = x.offering_id
          WHERE ox.semester_id = 3 AND x.classroom_id = r.classroom_id AND x.day_of_week = s.day_of_week
            AND x.start_time < s.end_time AND s.start_time < x.end_time)
   ORDER BY r.capacity FETCH FIRST 1 ROW ONLY;
  INSERT INTO schedules (offering_id, classroom_id, day_of_week, start_time, end_time)
  VALUES (v_other, v_room, s.day_of_week, s.start_time, s.end_time);
  ROLLBACK TO c02;
  ut.no_error('C02 instructor double-booking rejected');
EXCEPTION WHEN OTHERS THEN
  ROLLBACK TO c02;
  ut.expect_error('C02 instructor double-booking rejected', -20008, SQLCODE, SQLERRM);
END;
/
BEGIN
  INSERT INTO schedules (offering_id, classroom_id, day_of_week, start_time, end_time)
  VALUES ((SELECT offering_id FROM v_offering_overview WHERE course_code = 'MTH201' AND semester_code = '2026-FALL'),
          (SELECT classroom_id FROM classrooms WHERE room_code = 'B3-301'), 'THU', '18:00', '19:30');
  ut.no_error('C03 room smaller than offering capacity rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('C03 room smaller than offering capacity rejected', -20009, SQLCODE, SQLERRM);
END;
/
DECLARE
  s schedules%ROWTYPE;
BEGIN
  -- back-to-back booking (17:15-19:00 right after a class ending 17:15) is NOT a clash
  SELECT sc.* INTO s FROM schedules sc JOIN course_offerings o ON o.offering_id = sc.offering_id
   WHERE o.semester_id = 3 AND sc.end_time = '17:15' FETCH FIRST 1 ROW ONLY;
  INSERT INTO schedules (offering_id, classroom_id, day_of_week, start_time, end_time, session_type)
  VALUES (s.offering_id, s.classroom_id, s.day_of_week, '17:15', '19:00', 'TUTORIAL');
  ut.result('C04 adjacent (non-overlapping) slot accepted', TRUE, s.day_of_week || ' 17:15-19:00');
EXCEPTION WHEN OTHERS THEN ut.result('C04 adjacent (non-overlapping) slot accepted', FALSE, SQLERRM);
END;
/

PROMPT
PROMPT ================= D. SESSIONS AND ATTENDANCE =================
DECLARE
  v_sch NUMBER; v_day CHAR(3);
BEGIN
  SELECT sc.schedule_id, sc.day_of_week INTO v_sch, v_day FROM schedules sc
    JOIN v_offering_overview v ON v.offering_id = sc.offering_id
   WHERE v.course_code = 'CS311' AND v.semester_code = '2026-FALL' AND sc.session_type = 'LECTURE';
  -- 2026-11-30 is a Monday; pick +1 day if the class is on Monday
  INSERT INTO class_sessions (schedule_id, session_date)
  VALUES (v_sch, CASE WHEN v_day = 'MON' THEN DATE '2026-12-01' ELSE DATE '2026-11-30' END);
  ut.no_error('D01 session on the wrong weekday rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('D01 session on the wrong weekday rejected', -20011, SQLCODE, SQLERRM);
END;
/
DECLARE
  v_sch NUMBER; v_day CHAR(3); v_date DATE;
BEGIN
  SELECT sc.schedule_id, sc.day_of_week, t.end_date INTO v_sch, v_day, v_date
    FROM schedules sc JOIN course_offerings o ON o.offering_id = sc.offering_id
    JOIN semesters t ON t.semester_id = o.semester_id
   WHERE o.semester_id = 3 ORDER BY sc.schedule_id FETCH FIRST 1 ROW ONLY;
  -- first date AFTER the semester that falls on the correct weekday, so only
  -- the "outside the semester" rule can reject it
  v_date := v_date + 1;
  WHILE TO_CHAR(v_date, 'DY', 'NLS_DATE_LANGUAGE=ENGLISH') <> v_day LOOP
    v_date := v_date + 1;
  END LOOP;
  INSERT INTO class_sessions (schedule_id, session_date) VALUES (v_sch, v_date);
  ut.no_error('D02 session outside the semester rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('D02 session outside the semester rejected', -20011, SQLCODE, SQLERRM);
END;
/
DECLARE
  v_sch NUMBER; v_date DATE; v_ses NUMBER; n NUMBER;
BEGIN
  -- create week-9 session of CS311 and take attendance through the package
  SELECT sc.schedule_id, MAX(cs.session_date) + 7 INTO v_sch, v_date
    FROM schedules sc JOIN class_sessions cs ON cs.schedule_id = sc.schedule_id
    JOIN v_offering_overview v ON v.offering_id = sc.offering_id
   WHERE v.course_code = 'CS311' AND v.semester_code = '2026-FALL' AND sc.session_type = 'LECTURE'
   GROUP BY sc.schedule_id;
  INSERT INTO class_sessions (schedule_id, session_date, topic) VALUES (v_sch, v_date, 'Week 9: test')
  RETURNING session_id INTO v_ses;
  pkg_academic.record_attendance(v_ses, '20230006', 'LATE', 10);
  SELECT COUNT(*) INTO n FROM attendance WHERE session_id = v_ses;
  ut.result('D03 attendance recorded (LATE, 10 min)', n = 1, 'session ' || v_ses);
  BEGIN
    pkg_academic.record_attendance(v_ses, '20230006', 'PRESENT');
    ut.no_error('D04 duplicate attendance for same session rejected');
  EXCEPTION WHEN OTHERS THEN ut.expect_error('D04 duplicate attendance for same session rejected', -20019, SQLCODE, SQLERRM);
  END;
  BEGIN
    pkg_academic.record_attendance(v_ses, '20240006', 'PRESENT');   -- suspended, not in CS311
    ut.no_error('D05 attendance for a student not in the course rejected');
  EXCEPTION WHEN OTHERS THEN ut.expect_error('D05 attendance for a student not in the course rejected', -20010, SQLCODE, SQLERRM);
  END;
  BEGIN
    INSERT INTO attendance (session_id, enrollment_id, status)
    VALUES (v_ses, (SELECT MIN(enrollment_id) FROM enrollments WHERE offering_id =
                    (SELECT offering_id FROM v_offering_overview WHERE course_code = 'AI321' AND semester_code = '2026-FALL')),
            'PRESENT');
    ut.no_error('D06 trigger rejects attendance from another course');
  EXCEPTION WHEN OTHERS THEN ut.expect_error('D06 trigger rejects attendance from another course', -20010, SQLCODE, SQLERRM);
  END;
END;
/
DECLARE
  v_ses NUMBER; v_enr NUMBER;
BEGIN
  SELECT cs.session_id, MIN(e.enrollment_id) INTO v_ses, v_enr
    FROM class_sessions cs JOIN schedules sc ON sc.schedule_id = cs.schedule_id
    JOIN enrollments e ON e.offering_id = sc.offering_id AND e.status = 'ENROLLED'
   WHERE cs.status = 'CANCELLED' GROUP BY cs.session_id FETCH FIRST 1 ROW ONLY;
  INSERT INTO attendance (session_id, enrollment_id, status) VALUES (v_ses, v_enr, 'PRESENT');
  ut.no_error('D07 attendance for a cancelled session rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('D07 attendance for a cancelled session rejected', -20011, SQLCODE, SQLERRM);
END;
/

PROMPT
PROMPT ================= E. GRADES, RESULTS AND GPA =================
DECLARE
  v_enr NUMBER := ut.enr('20230001', 'CS201', '2026-FALL');
  g grades%ROWTYPE; v_audit_before NUMBER; v_audit_after NUMBER;
BEGIN
  SELECT COUNT(*) INTO v_audit_before FROM grade_audit;
  pkg_academic.record_grade(v_enr, p_final => 45);
  SELECT * INTO g FROM grades WHERE enrollment_id = v_enr;
  ut.result('E01 final mark entered -> total, letter and points computed',
            g.total_mark = g.coursework_mark + g.midterm_mark + 45
            AND g.letter_grade = fn_letter_grade(g.total_mark)
            AND g.grade_points = fn_grade_points(g.letter_grade),
            g.coursework_mark || '+' || g.midterm_mark || '+45 = ' || g.total_mark || ' -> ' ||
            g.letter_grade || ' (' || g.grade_points || ')');
  SELECT COUNT(*) INTO v_audit_after FROM grade_audit;
  ut.result('E02 trigger wrote a GRADE_AUDIT row for the change', v_audit_after = v_audit_before + 1,
            'audit rows ' || v_audit_before || ' -> ' || v_audit_after);
END;
/
BEGIN
  pkg_academic.record_grade(ut.enr('20250002', 'CS311', '2026-FALL'), p_final => 40);
  ut.no_error('E03 barred student (absence 37.5%) cannot get a final mark');
EXCEPTION WHEN OTHERS THEN ut.expect_error('E03 barred student (absence 37.5%) cannot get a final mark', -20013, SQLCODE, SQLERRM);
END;
/
DECLARE
  v_enr NUMBER := ut.enr('20230006', 'CS311', '2026-FALL');
BEGIN
  pkg_academic.record_grade(v_enr, p_final => 30);
  ut.result('E04 borderline absence 25.0% is allowed (rule is > 25%)', TRUE,
            'absence ' || fn_absence_pct(v_enr) || '%');
EXCEPTION WHEN OTHERS THEN ut.result('E04 borderline absence 25.0% is allowed (rule is > 25%)', FALSE, SQLERRM);
END;
/
DECLARE
  v_enr NUMBER;
BEGIN
  SELECT MIN(enrollment_id) INTO v_enr FROM grades WHERE is_published = 'Y';
  pkg_academic.record_grade(v_enr, p_final => 10);
  ut.no_error('E05 published result cannot be changed');
EXCEPTION WHEN OTHERS THEN ut.expect_error('E05 published result cannot be changed', -20012, SQLCODE, SQLERRM);
END;
/
DECLARE v NUMBER;
BEGIN
  pkg_academic.publish_results('CS311', '2026-FALL', 1, v);
  ut.no_error('E06 publishing incomplete results rejected');
EXCEPTION WHEN OTHERS THEN ut.expect_error('E06 publishing incomplete results rejected', -20016, SQLCODE, SQLERRM);
END;
/
DECLARE
  v_pub NUMBER; v_active NUMBER; v_completed NUMBER;
BEGIN
  -- complete every CS201 mark, then publish
  FOR r IN (SELECT e.enrollment_id FROM enrollments e
              JOIN course_offerings o ON o.offering_id = e.offering_id
              JOIN courses c ON c.course_id = o.course_id
              JOIN semesters t ON t.semester_id = o.semester_id
             WHERE c.course_code = 'CS201' AND t.semester_code = '2026-FALL' AND e.status <> 'DROPPED') LOOP
    pkg_academic.record_grade(r.enrollment_id, p_coursework => 24, p_midterm => 15, p_final => 38);
  END LOOP;
  SELECT enrolled INTO v_active FROM v_offering_overview WHERE course_code = 'CS201' AND semester_code = '2026-FALL';
  pkg_academic.publish_results('CS201', '2026-FALL', 1, v_pub);
  SELECT COUNT(*) INTO v_completed FROM enrollments
   WHERE offering_id = (SELECT offering_id FROM v_offering_overview WHERE course_code = 'CS201' AND semester_code = '2026-FALL')
     AND status = 'COMPLETED';
  ut.result('E07 complete results published; enrollments COMPLETED',
            v_pub = v_active AND v_completed = v_active, v_pub || ' published, ' || v_completed || ' completed');
EXCEPTION WHEN OTHERS THEN ut.result('E07 complete results published; enrollments COMPLETED', FALSE, SQLERRM);
END;
/
DECLARE
  v_sid NUMBER; v_fn NUMBER; v_manual NUMBER;
BEGIN
  SELECT student_id INTO v_sid FROM students WHERE student_code = '20240001';
  v_fn := fn_student_gpa(v_sid);
  SELECT ROUND(SUM(g.grade_points * c.credit_hours) / SUM(c.credit_hours), 2) INTO v_manual
    FROM grades g JOIN enrollments e ON e.enrollment_id = g.enrollment_id
    JOIN course_offerings o ON o.offering_id = e.offering_id JOIN courses c ON c.course_id = o.course_id
   WHERE e.student_id = v_sid AND g.is_published = 'Y';
  ut.result('E08 fn_student_gpa equals manual weighted average', v_fn = v_manual,
            'function ' || v_fn || ' = manual ' || v_manual);
  ut.result('E09 pkg_academic.semester_gpa (package function) works',
            pkg_academic.semester_gpa('20240001') = v_fn, 'cumulative ' || pkg_academic.semester_gpa('20240001'));
END;
/
BEGIN
  ut.result('E10 grade scale boundaries 90/89.99/50/49.99',
            fn_letter_grade(90) = 'A' AND fn_letter_grade(89.99) = 'A-' AND fn_letter_grade(50) = 'D'
            AND fn_letter_grade(49.99) = 'F' AND fn_grade_points('B+') = 3.3,
            'A, A-, D, F, B+=3.3');
END;
/
DECLARE v VARCHAR2(2);
BEGIN
  v := fn_letter_grade(101);
  ut.no_error('E11 fn_letter_grade rejects a total above 100');
EXCEPTION WHEN OTHERS THEN ut.expect_error('E11 fn_letter_grade rejects a total above 100', -20020, SQLCODE, SQLERRM);
END;
/
DECLARE v NUMBER;
BEGIN
  v := fn_student_gpa(-1);
  ut.no_error('E12 fn_student_gpa raises for an unknown student');
EXCEPTION WHEN OTHERS THEN ut.expect_error('E12 fn_student_gpa raises for an unknown student', -20001, SQLCODE, SQLERRM);
END;
/

PROMPT
PROMPT ================= F. FEES AND PAYMENTS =================
DECLARE
  v_id NUMBER; v_status VARCHAR2(10); v_paid NUMBER; v_bal NUMBER;
BEGIN
  pkg_finance.record_payment('20250002', '2026-FALL', 1000, 'FAWRY', 'TEST-PAY-0001', v_id, v_status);
  SELECT amount_paid, balance INTO v_paid, v_bal FROM v_fee_status
   WHERE student_code = '20250002' AND semester_code = '2026-FALL';
  ut.result('F01 first payment on UNPAID invoice -> PARTIAL', v_status = 'PARTIAL' AND v_paid = 1000,
            'paid ' || v_paid || ', balance ' || v_bal);
  pkg_finance.record_payment('20250002', '2026-FALL', v_bal, 'INSTAPAY', 'TEST-PAY-0002', v_id, v_status);
  SELECT balance INTO v_bal FROM v_fee_status WHERE student_code = '20250002' AND semester_code = '2026-FALL';
  ut.result('F02 paying the exact balance -> PAID, balance 0', v_status = 'PAID' AND v_bal = 0, 'status ' || v_status);
  BEGIN
    pkg_finance.record_payment('20250002', '2026-FALL', 1, 'CASH', 'TEST-PAY-0003', v_id, v_status);
    ut.no_error('F03 overpayment rejected');
  EXCEPTION WHEN OTHERS THEN ut.expect_error('F03 overpayment rejected', -20014, SQLCODE, SQLERRM);
  END;
  BEGIN
    pkg_finance.record_payment('20230002', '2026-FALL', 0, 'CASH', 'TEST-PAY-0004', v_id, v_status);
    ut.no_error('F04 zero/negative amount rejected');
  EXCEPTION WHEN OTHERS THEN ut.expect_error('F04 zero/negative amount rejected', -20014, SQLCODE, SQLERRM);
  END;
  BEGIN
    pkg_finance.record_payment('20230002', '2026-FALL', 10, 'CASH', 'TEST-PAY-0001', v_id, v_status);
    ut.no_error('F05 duplicate receipt reference rejected');
  EXCEPTION WHEN OTHERS THEN ut.expect_error('F05 duplicate receipt reference rejected', -20014, SQLCODE, SQLERRM);
  END;
  BEGIN
    pkg_finance.record_payment('20240006', '2026-FALL', 10, 'CASH', 'TEST-PAY-0005', v_id, v_status);
    ut.no_error('F06 payment without an invoice rejected');
  EXCEPTION WHEN OTHERS THEN ut.expect_error('F06 payment without an invoice rejected', -20015, SQLCODE, SQLERRM);
  END;
END;
/
DECLARE
  v_fee NUMBER; v_status VARCHAR2(10); v_paid_before NUMBER; v_paid_after NUMBER;
BEGIN
  SELECT fee_id INTO v_fee FROM v_fee_status WHERE status = 'UNPAID' FETCH FIRST 1 ROW ONLY;
  UPDATE student_fees SET status = 'PAID' WHERE fee_id = v_fee;     -- attempt to cheat
  SELECT status INTO v_status FROM student_fees WHERE fee_id = v_fee;
  ut.result('F07 trigger recomputes status (manual "PAID" ignored)', v_status = 'UNPAID', 'status stays ' || v_status);

  SELECT fee_id, amount_paid INTO v_fee, v_paid_before FROM student_fees
   WHERE fee_id = (SELECT f.fee_id FROM v_fee_status f WHERE f.student_code = '20250002' AND f.semester_code = '2026-FALL');
  DELETE FROM payments WHERE reference_no = 'TEST-PAY-0002';
  SELECT amount_paid, status INTO v_paid_after, v_status FROM student_fees WHERE fee_id = v_fee;
  ut.result('F08 deleting a payment reverses amount_paid and status', v_paid_after = 1000 AND v_status = 'PARTIAL',
            v_paid_before || ' -> ' || v_paid_after || ', ' || v_status);
END;
/
DECLARE
  v_sid NUMBER; v_code VARCHAR2(10); v_enr NUMBER; v_created NUMBER; f student_fees%ROWTYPE;
BEGIN
  sp_register_student('Test', 'Newcomer', '30607070101145', 'M', DATE '2006-07-07',
                      'test.newcomer@std.ums.edu.eg', NULL, 'cs', 2026, v_sid, v_code);
  ut.result('F09 sp_register_student generates the student code', v_code LIKE '2026____', 'code ' || v_code);
  pkg_enrollment.enroll_student(v_code, 'CS311', '2026-FALL', 1, v_enr);
  pkg_enrollment.enroll_student(v_code, 'MTH201', '2026-FALL', 1, v_enr);
  sp_generate_semester_fees('2026-FALL', v_created);
  SELECT * INTO f FROM student_fees WHERE student_id = v_sid;
  ut.result('F10 sp_generate_semester_fees: 6 cr x 1400 + 2500 services',
            v_created = 1 AND f.tuition_amount = 8400 AND f.total_amount = 10900 AND f.status = 'UNPAID',
            v_created || ' invoice, total ' || f.total_amount || ' EGP, ' || f.status);
  ut.result('F11 fn_fee_balance returns invoice balance / 0 without invoice',
            fn_fee_balance(v_sid, 3) = 10900 AND fn_fee_balance(v_sid, 1) = 0, 'balance ' || fn_fee_balance(v_sid, 3));
  BEGIN
    sp_register_student('Dup', 'Nid', '30607070101145', 'M', DATE '2006-07-07',
                        'other.mail@std.ums.edu.eg', NULL, 'CS', 2026, v_sid, v_code);
    ut.no_error('F12 duplicate national ID rejected by sp_register_student');
  EXCEPTION WHEN OTHERS THEN ut.expect_error('F12 duplicate national ID rejected by sp_register_student', -20022, SQLCODE, SQLERRM);
  END;
  BEGIN
    sp_register_student('No', 'Dept', '30607070101999', 'F', DATE '2006-07-07',
                        'no.dept@std.ums.edu.eg', NULL, 'MED', 2026, v_sid, v_code);
    ut.no_error('F13 unknown department rejected by sp_register_student');
  EXCEPTION WHEN OTHERS THEN ut.expect_error('F13 unknown department rejected by sp_register_student', -20021, SQLCODE, SQLERRM);
  END;
END;
/
DECLARE v VARCHAR2(10);
BEGIN
  v := pkg_finance.payment_status('20230002', '2026-FALL');
  ut.result('F14 pkg_finance.payment_status (package function)', v = 'PARTIAL', '20230002 is ' || v);
END;
/

PROMPT
PROMPT ================= H. CURSOR PROCEDURES (smoke tests) =================
DECLARE v NUMBER; v_status VARCHAR2(10);
BEGIN
  sp_close_full_offerings('2026-FALL', v);
  SELECT status INTO v_status FROM v_offering_overview WHERE course_code = 'AI321' AND semester_code = '2026-FALL';
  ut.result('H01 sp_close_full_offerings closes full offerings (FOR UPDATE cursor)',
            v >= 1 AND v_status = 'CLOSED', v || ' closed; AI321 is ' || v_status);
EXCEPTION WHEN OTHERS THEN ut.result('H01 sp_close_full_offerings closes full offerings (FOR UPDATE cursor)', FALSE, SQLERRM);
END;
/
BEGIN
  sp_print_transcript('00000000');
  ut.no_error('H02 transcript of unknown student raises -20001');
EXCEPTION WHEN OTHERS THEN ut.expect_error('H02 transcript of unknown student raises -20001', -20001, SQLCODE, SQLERRM);
END;
/

PROMPT
PROMPT ================= CLEAN-UP =================
ROLLBACK;
PROMPT ROLLBACK done: every change made by the tests has been undone.
EXEC ut.summary
DROP PACKAGE ut;
