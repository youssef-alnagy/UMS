--------------------------------------------------------------------------------
-- 07_packages.sql
-- RUN AS : UMS (FREEPDB1)
--
-- PACKAGES group related procedures/functions behind a public specification
-- (the "contract") and a private body (the implementation).
--
--   ums_errors      spec only: named exceptions for every application error
--                   code, so callers can write  WHEN ums_errors.e_offering_full
--   pkg_enrollment  registration workflow (enroll / drop / seats left)
--                   * overloaded enroll_student (by codes or by IDs)
--                   * concurrency control: SELECT ... FOR UPDATE on the offering
--   pkg_academic    attendance, grade entry, result publishing, GPA
--   pkg_finance     payments and payment status
--
-- None of these procedures COMMIT: the caller owns the transaction.
--------------------------------------------------------------------------------
SET ECHO OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE

------------------------------------------------------------------ UMS_ERRORS
CREATE OR REPLACE PACKAGE ums_errors IS
  e_student_not_found     EXCEPTION; PRAGMA EXCEPTION_INIT(e_student_not_found,     -20001);
  e_offering_not_found    EXCEPTION; PRAGMA EXCEPTION_INIT(e_offering_not_found,    -20002);
  e_offering_not_open     EXCEPTION; PRAGMA EXCEPTION_INIT(e_offering_not_open,     -20003);
  e_offering_full         EXCEPTION; PRAGMA EXCEPTION_INIT(e_offering_full,         -20004);
  e_already_enrolled      EXCEPTION; PRAGMA EXCEPTION_INIT(e_already_enrolled,      -20005);
  e_credit_limit          EXCEPTION; PRAGMA EXCEPTION_INIT(e_credit_limit,          -20006);
  e_room_clash            EXCEPTION; PRAGMA EXCEPTION_INIT(e_room_clash,            -20007);
  e_instructor_clash      EXCEPTION; PRAGMA EXCEPTION_INIT(e_instructor_clash,      -20008);
  e_room_too_small        EXCEPTION; PRAGMA EXCEPTION_INIT(e_room_too_small,        -20009);
  e_attendance_mismatch   EXCEPTION; PRAGMA EXCEPTION_INIT(e_attendance_mismatch,   -20010);
  e_invalid_session       EXCEPTION; PRAGMA EXCEPTION_INIT(e_invalid_session,       -20011);
  e_result_published      EXCEPTION; PRAGMA EXCEPTION_INIT(e_result_published,      -20012);
  e_barred_from_exam      EXCEPTION; PRAGMA EXCEPTION_INIT(e_barred_from_exam,      -20013);
  e_invalid_payment       EXCEPTION; PRAGMA EXCEPTION_INIT(e_invalid_payment,       -20014);
  e_invoice_not_found     EXCEPTION; PRAGMA EXCEPTION_INIT(e_invoice_not_found,     -20015);
  e_results_incomplete    EXCEPTION; PRAGMA EXCEPTION_INIT(e_results_incomplete,    -20016);
  e_student_not_active    EXCEPTION; PRAGMA EXCEPTION_INIT(e_student_not_active,    -20017);
  e_enrollment_not_found  EXCEPTION; PRAGMA EXCEPTION_INIT(e_enrollment_not_found,  -20018);
  e_duplicate_attendance  EXCEPTION; PRAGMA EXCEPTION_INIT(e_duplicate_attendance,  -20019);
END ums_errors;
/

------------------------------------------------------------------ PKG_ENROLLMENT
CREATE OR REPLACE PACKAGE pkg_enrollment IS
  -- Maximum credit hours a student may register in one semester
  c_max_credits CONSTANT PLS_INTEGER := 18;

  FUNCTION seats_left (p_offering_id IN course_offerings.offering_id%TYPE) RETURN NUMBER;

  -- Overload 1: by surrogate IDs (used by applications)
  PROCEDURE enroll_student (
    p_student_id    IN  students.student_id%TYPE,
    p_offering_id   IN  course_offerings.offering_id%TYPE,
    o_enrollment_id OUT enrollments.enrollment_id%TYPE);

  -- Overload 2: by human-readable codes (used in demos / by registrars)
  PROCEDURE enroll_student (
    p_student_code  IN  students.student_code%TYPE,
    p_course_code   IN  courses.course_code%TYPE,
    p_semester_code IN  semesters.semester_code%TYPE,
    p_section_no    IN  course_offerings.section_no%TYPE DEFAULT 1,
    o_enrollment_id OUT enrollments.enrollment_id%TYPE);

  PROCEDURE drop_enrollment (p_enrollment_id IN enrollments.enrollment_id%TYPE);
END pkg_enrollment;
/

CREATE OR REPLACE PACKAGE BODY pkg_enrollment IS

  FUNCTION seats_left (p_offering_id IN course_offerings.offering_id%TYPE) RETURN NUMBER
  IS
    v_capacity course_offerings.capacity%TYPE;
    v_active   NUMBER;
  BEGIN
    SELECT capacity INTO v_capacity FROM course_offerings WHERE offering_id = p_offering_id;
    SELECT COUNT(*) INTO v_active
      FROM enrollments WHERE offering_id = p_offering_id AND status <> 'DROPPED';
    RETURN v_capacity - v_active;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RAISE_APPLICATION_ERROR(-20002, 'Offering ' || p_offering_id || ' does not exist');
  END seats_left;

  PROCEDURE enroll_student (
    p_student_id    IN  students.student_id%TYPE,
    p_offering_id   IN  course_offerings.offering_id%TYPE,
    o_enrollment_id OUT enrollments.enrollment_id%TYPE)
  IS
    v_student_status  students.status%TYPE;
    v_offer           course_offerings%ROWTYPE;
    v_sem_status      semesters.status%TYPE;
    v_new_credits     courses.credit_hours%TYPE;
    v_current_credits NUMBER;
    v_existing_id     enrollments.enrollment_id%TYPE;
    v_existing_status enrollments.status%TYPE;
  BEGIN
    -- 1. Student must exist and be ACTIVE
    BEGIN
      SELECT status INTO v_student_status FROM students WHERE student_id = p_student_id;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20001, 'Student ' || p_student_id || ' does not exist');
    END;
    IF v_student_status <> 'ACTIVE' THEN
      RAISE_APPLICATION_ERROR(-20017, 'Student ' || p_student_id || ' is ' || v_student_status ||
                                      ' and cannot register');
    END IF;

    -- 2. CONCURRENCY CONTROL: lock the offering row before counting seats.
    --    Any other session enrolling into the SAME offering now waits here
    --    until we COMMIT/ROLLBACK, then re-reads the committed seat count.
    --    Different offerings are not blocked (row-level, not table-level lock).
    BEGIN
      SELECT * INTO v_offer FROM course_offerings
       WHERE offering_id = p_offering_id
         FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20002, 'Offering ' || p_offering_id || ' does not exist');
    END;

    SELECT status INTO v_sem_status FROM semesters WHERE semester_id = v_offer.semester_id;
    IF v_offer.status <> 'OPEN' OR v_sem_status NOT IN ('OPEN', 'IN_PROGRESS') THEN
      RAISE_APPLICATION_ERROR(-20003, 'Offering ' || p_offering_id ||
        ' is not open for registration (offering ' || v_offer.status ||
        ', semester ' || v_sem_status || ')');
    END IF;

    -- 3. Duplicate enrollment check (a previously DROPPED row may be re-activated)
    BEGIN
      SELECT enrollment_id, status INTO v_existing_id, v_existing_status
        FROM enrollments
       WHERE student_id = p_student_id AND offering_id = p_offering_id;
      IF v_existing_status <> 'DROPPED' THEN
        RAISE_APPLICATION_ERROR(-20005, 'Student ' || p_student_id ||
          ' is already enrolled in offering ' || p_offering_id ||
          ' (enrollment ' || v_existing_id || ')');
      END IF;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN v_existing_id := NULL;   -- never enrolled: fine
    END;

    -- 4. Capacity check (safe: we hold the lock on the offering row)
    IF seats_left(p_offering_id) <= 0 THEN
      RAISE_APPLICATION_ERROR(-20004, 'Offering ' || p_offering_id ||
        ' is full (capacity ' || v_offer.capacity || ')');
    END IF;

    -- 5. Credit-hour limit for the semester
    SELECT credit_hours INTO v_new_credits FROM courses WHERE course_id = v_offer.course_id;
    SELECT NVL(SUM(c.credit_hours), 0) INTO v_current_credits
      FROM enrollments e
      JOIN course_offerings o ON o.offering_id = e.offering_id
      JOIN courses          c ON c.course_id   = o.course_id
     WHERE e.student_id = p_student_id
       AND o.semester_id = v_offer.semester_id
       AND e.status <> 'DROPPED';
    IF v_current_credits + v_new_credits > c_max_credits THEN
      RAISE_APPLICATION_ERROR(-20006, 'Credit limit exceeded: ' || v_current_credits ||
        ' + ' || v_new_credits || ' > ' || c_max_credits || ' credit hours');
    END IF;

    -- 6. Register
    IF v_existing_id IS NOT NULL THEN
      UPDATE enrollments
         SET status = 'ENROLLED', enrollment_date = SYSDATE
       WHERE enrollment_id = v_existing_id;
      o_enrollment_id := v_existing_id;
    ELSE
      INSERT INTO enrollments (student_id, offering_id, enrollment_date, status)
      VALUES (p_student_id, p_offering_id, SYSDATE, 'ENROLLED')
      RETURNING enrollment_id INTO o_enrollment_id;
    END IF;
  END enroll_student;

  PROCEDURE enroll_student (
    p_student_code  IN  students.student_code%TYPE,
    p_course_code   IN  courses.course_code%TYPE,
    p_semester_code IN  semesters.semester_code%TYPE,
    p_section_no    IN  course_offerings.section_no%TYPE DEFAULT 1,
    o_enrollment_id OUT enrollments.enrollment_id%TYPE)
  IS
    v_student_id  students.student_id%TYPE;
    v_offering_id course_offerings.offering_id%TYPE;
  BEGIN
    BEGIN
      SELECT student_id INTO v_student_id FROM students WHERE student_code = p_student_code;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20001, 'Student "' || p_student_code || '" does not exist');
    END;
    BEGIN
      SELECT o.offering_id INTO v_offering_id
        FROM course_offerings o
        JOIN courses   c ON c.course_id   = o.course_id
        JOIN semesters t ON t.semester_id = o.semester_id
       WHERE c.course_code = UPPER(p_course_code)
         AND t.semester_code = UPPER(p_semester_code)
         AND o.section_no = p_section_no;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20002, 'No offering of ' || p_course_code || ' section ' ||
                                        p_section_no || ' in ' || p_semester_code);
    END;
    enroll_student(v_student_id, v_offering_id, o_enrollment_id);   -- call overload 1
  END enroll_student;

  PROCEDURE drop_enrollment (p_enrollment_id IN enrollments.enrollment_id%TYPE)
  IS
  BEGIN
    UPDATE enrollments SET status = 'DROPPED'
     WHERE enrollment_id = p_enrollment_id AND status = 'ENROLLED';
    IF SQL%ROWCOUNT = 0 THEN
      RAISE_APPLICATION_ERROR(-20018, 'No active enrollment ' || p_enrollment_id || ' to drop');
    END IF;
  END drop_enrollment;

END pkg_enrollment;
/

------------------------------------------------------------------ PKG_ACADEMIC
CREATE OR REPLACE PACKAGE pkg_academic IS
  -- Absence above this percentage bars a student from the final exam
  c_max_absence_pct CONSTANT NUMBER := 25;

  PROCEDURE record_attendance (
    p_session_id   IN class_sessions.session_id%TYPE,
    p_student_code IN students.student_code%TYPE,
    p_status       IN attendance.status%TYPE,
    p_minutes_late IN attendance.minutes_late%TYPE DEFAULT 0);

  -- Inserts or updates the marks of one enrollment. NULL keeps the current mark.
  PROCEDURE record_grade (
    p_enrollment_id IN enrollments.enrollment_id%TYPE,
    p_coursework    IN grades.coursework_mark%TYPE DEFAULT NULL,
    p_midterm       IN grades.midterm_mark%TYPE    DEFAULT NULL,
    p_final         IN grades.final_mark%TYPE      DEFAULT NULL);

  -- Publishes all results of one offering (all marks must be complete).
  PROCEDURE publish_results (
    p_course_code   IN  courses.course_code%TYPE,
    p_semester_code IN  semesters.semester_code%TYPE,
    p_section_no    IN  course_offerings.section_no%TYPE DEFAULT 1,
    o_published     OUT NUMBER);

  FUNCTION semester_gpa (
    p_student_code  IN students.student_code%TYPE,
    p_semester_code IN semesters.semester_code%TYPE DEFAULT NULL) RETURN NUMBER;
END pkg_academic;
/

CREATE OR REPLACE PACKAGE BODY pkg_academic IS

  PROCEDURE record_attendance (
    p_session_id   IN class_sessions.session_id%TYPE,
    p_student_code IN students.student_code%TYPE,
    p_status       IN attendance.status%TYPE,
    p_minutes_late IN attendance.minutes_late%TYPE DEFAULT 0)
  IS
    v_enrollment_id enrollments.enrollment_id%TYPE;
  BEGIN
    -- Find the student's enrollment in the offering this session belongs to
    SELECT e.enrollment_id INTO v_enrollment_id
      FROM class_sessions cs
      JOIN schedules   sc ON sc.schedule_id = cs.schedule_id
      JOIN enrollments e  ON e.offering_id  = sc.offering_id
      JOIN students    s  ON s.student_id   = e.student_id
     WHERE cs.session_id   = p_session_id
       AND s.student_code  = p_student_code;

    INSERT INTO attendance (session_id, enrollment_id, status, minutes_late, recorded_at)
    VALUES (p_session_id, v_enrollment_id, UPPER(p_status), NVL(p_minutes_late, 0), SYSDATE);
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RAISE_APPLICATION_ERROR(-20010, 'Student ' || p_student_code ||
        ' is not enrolled in the course of session ' || p_session_id ||
        ' (or the session does not exist)');
    WHEN DUP_VAL_ON_INDEX THEN
      -- uq_attendance_session_enr fired: attendance already taken
      RAISE_APPLICATION_ERROR(-20019, 'Attendance for student ' || p_student_code ||
        ' in session ' || p_session_id || ' is already recorded');
  END record_attendance;

  PROCEDURE record_grade (
    p_enrollment_id IN enrollments.enrollment_id%TYPE,
    p_coursework    IN grades.coursework_mark%TYPE DEFAULT NULL,
    p_midterm       IN grades.midterm_mark%TYPE    DEFAULT NULL,
    p_final         IN grades.final_mark%TYPE      DEFAULT NULL)
  IS
    v_enr_status enrollments.status%TYPE;
    v_published  grades.is_published%TYPE;
    v_absence    NUMBER;
  BEGIN
    BEGIN
      SELECT status INTO v_enr_status FROM enrollments WHERE enrollment_id = p_enrollment_id;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20018, 'Enrollment ' || p_enrollment_id || ' does not exist');
    END;
    IF v_enr_status = 'DROPPED' THEN
      RAISE_APPLICATION_ERROR(-20018, 'Enrollment ' || p_enrollment_id || ' was dropped');
    END IF;

    -- Published results are frozen (changes would need a formal appeal process)
    BEGIN
      SELECT is_published INTO v_published FROM grades WHERE enrollment_id = p_enrollment_id;
      IF v_published = 'Y' THEN
        RAISE_APPLICATION_ERROR(-20012, 'Result of enrollment ' || p_enrollment_id ||
                                        ' is already published and cannot be changed');
      END IF;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN NULL;      -- first marks for this enrollment
    END;

    -- Exam-bar rule: a final mark cannot be entered for a barred student
    IF p_final IS NOT NULL THEN
      v_absence := fn_absence_pct(p_enrollment_id);
      IF v_absence > c_max_absence_pct THEN
        RAISE_APPLICATION_ERROR(-20013, 'Student is barred from the final exam: absence ' ||
          v_absence || '% > ' || c_max_absence_pct || '%');
      END IF;
    END IF;

    -- Insert or update in one statement (MERGE = "upsert").
    -- Triggers compute the letter grade and write the audit trail on update.
    MERGE INTO grades g
    USING (SELECT p_enrollment_id AS enrollment_id FROM dual) src
       ON (g.enrollment_id = src.enrollment_id)
     WHEN MATCHED THEN UPDATE SET
          g.coursework_mark = NVL(p_coursework, g.coursework_mark),
          g.midterm_mark    = NVL(p_midterm,    g.midterm_mark),
          g.final_mark      = NVL(p_final,      g.final_mark)
     WHEN NOT MATCHED THEN INSERT (enrollment_id, coursework_mark, midterm_mark, final_mark)
          VALUES (p_enrollment_id, p_coursework, p_midterm, p_final);
  END record_grade;

  PROCEDURE publish_results (
    p_course_code   IN  courses.course_code%TYPE,
    p_semester_code IN  semesters.semester_code%TYPE,
    p_section_no    IN  course_offerings.section_no%TYPE DEFAULT 1,
    o_published     OUT NUMBER)
  IS
    v_offering_id course_offerings.offering_id%TYPE;
    v_missing     NUMBER;
  BEGIN
    SELECT o.offering_id INTO v_offering_id
      FROM course_offerings o
      JOIN courses   c ON c.course_id   = o.course_id
      JOIN semesters t ON t.semester_id = o.semester_id
     WHERE c.course_code = UPPER(p_course_code)
       AND t.semester_code = UPPER(p_semester_code)
       AND o.section_no = p_section_no;

    -- Every active enrollment needs a complete grade before publishing
    SELECT COUNT(*) INTO v_missing
      FROM enrollments e
      LEFT JOIN grades g ON g.enrollment_id = e.enrollment_id
     WHERE e.offering_id = v_offering_id
       AND e.status <> 'DROPPED'
       AND (g.grade_id IS NULL OR g.total_mark IS NULL);
    IF v_missing > 0 THEN
      RAISE_APPLICATION_ERROR(-20016, v_missing ||
        ' student(s) still have incomplete marks; results not published');
    END IF;

    UPDATE grades SET is_published = 'Y', published_at = SYSDATE
     WHERE is_published = 'N'
       AND enrollment_id IN (SELECT enrollment_id FROM enrollments
                              WHERE offering_id = v_offering_id AND status <> 'DROPPED');
    o_published := SQL%ROWCOUNT;

    UPDATE enrollments SET status = 'COMPLETED'
     WHERE offering_id = v_offering_id AND status = 'ENROLLED';
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RAISE_APPLICATION_ERROR(-20002, 'No offering of ' || p_course_code || ' section ' ||
                                      p_section_no || ' in ' || p_semester_code);
  END publish_results;

  FUNCTION semester_gpa (
    p_student_code  IN students.student_code%TYPE,
    p_semester_code IN semesters.semester_code%TYPE DEFAULT NULL) RETURN NUMBER
  IS
    v_student_id  students.student_id%TYPE;
    v_semester_id semesters.semester_id%TYPE;
  BEGIN
    BEGIN
      SELECT student_id INTO v_student_id FROM students WHERE student_code = p_student_code;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20001, 'Student "' || p_student_code || '" does not exist');
    END;
    IF p_semester_code IS NOT NULL THEN
      SELECT semester_id INTO v_semester_id
        FROM semesters WHERE semester_code = UPPER(p_semester_code);
    END IF;
    RETURN fn_student_gpa(v_student_id, v_semester_id);
  END semester_gpa;

END pkg_academic;
/

------------------------------------------------------------------ PKG_FINANCE
CREATE OR REPLACE PACKAGE pkg_finance IS
  PROCEDURE record_payment (
    p_student_code  IN  students.student_code%TYPE,
    p_semester_code IN  semesters.semester_code%TYPE,
    p_amount        IN  payments.amount%TYPE,
    p_method        IN  payments.method%TYPE,
    p_reference_no  IN  payments.reference_no%TYPE,
    o_payment_id    OUT payments.payment_id%TYPE,
    o_new_status    OUT student_fees.status%TYPE);

  FUNCTION payment_status (
    p_student_code  IN students.student_code%TYPE,
    p_semester_code IN semesters.semester_code%TYPE) RETURN VARCHAR2;
END pkg_finance;
/

CREATE OR REPLACE PACKAGE BODY pkg_finance IS

  -- Private helper (not in the spec, so it cannot be called from outside)
  FUNCTION find_fee_id (
    p_student_code  IN students.student_code%TYPE,
    p_semester_code IN semesters.semester_code%TYPE) RETURN student_fees.fee_id%TYPE
  IS
    v_fee_id student_fees.fee_id%TYPE;
  BEGIN
    SELECT f.fee_id INTO v_fee_id
      FROM student_fees f
      JOIN students  s ON s.student_id  = f.student_id
      JOIN semesters t ON t.semester_id = f.semester_id
     WHERE s.student_code = p_student_code
       AND t.semester_code = UPPER(p_semester_code);
    RETURN v_fee_id;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RAISE_APPLICATION_ERROR(-20015, 'No invoice for student ' || p_student_code ||
                                      ' in ' || p_semester_code);
  END find_fee_id;

  PROCEDURE record_payment (
    p_student_code  IN  students.student_code%TYPE,
    p_semester_code IN  semesters.semester_code%TYPE,
    p_amount        IN  payments.amount%TYPE,
    p_method        IN  payments.method%TYPE,
    p_reference_no  IN  payments.reference_no%TYPE,
    o_payment_id    OUT payments.payment_id%TYPE,
    o_new_status    OUT student_fees.status%TYPE)
  IS
    v_fee_id student_fees.fee_id%TYPE;
  BEGIN
    IF p_amount IS NULL OR p_amount <= 0 THEN
      RAISE_APPLICATION_ERROR(-20014, 'Payment amount must be a positive number');
    END IF;

    v_fee_id := find_fee_id(p_student_code, p_semester_code);

    -- trg_payments_sync_fee locks the invoice, rejects overpayment (-20014)
    -- and updates amount_paid; trg_fees_bi_status then updates the status.
    INSERT INTO payments (fee_id, amount, payment_date, method, reference_no)
    VALUES (v_fee_id, p_amount, SYSDATE, UPPER(p_method), p_reference_no)
    RETURNING payment_id INTO o_payment_id;

    SELECT status INTO o_new_status FROM student_fees WHERE fee_id = v_fee_id;
  EXCEPTION
    WHEN DUP_VAL_ON_INDEX THEN
      RAISE_APPLICATION_ERROR(-20014, 'Payment reference ' || p_reference_no ||
                                      ' was already used');
  END record_payment;

  FUNCTION payment_status (
    p_student_code  IN students.student_code%TYPE,
    p_semester_code IN semesters.semester_code%TYPE) RETURN VARCHAR2
  IS
    v_status student_fees.status%TYPE;
    v_fee_id student_fees.fee_id%TYPE;
  BEGIN
    -- A private function cannot be called inside a SQL statement (PLS-00231),
    -- so call it in PL/SQL first.
    v_fee_id := find_fee_id(p_student_code, p_semester_code);
    SELECT status INTO v_status FROM student_fees WHERE fee_id = v_fee_id;
    RETURN v_status;
  END payment_status;

END pkg_finance;
/

PROMPT Packages created.
