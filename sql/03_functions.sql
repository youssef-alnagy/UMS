--------------------------------------------------------------------------------
-- 03_functions.sql
-- RUN AS : UMS (FREEPDB1)
--
-- Stand-alone PL/SQL FUNCTIONS. Each one is used elsewhere in the project:
--   fn_letter_grade   -> trigger trg_grades_bi_letter, views
--   fn_grade_points   -> trigger trg_grades_bi_letter
--   fn_student_gpa    -> view v_student_gpa, pkg_academic, transcript cursor
--   fn_absence_pct    -> pkg_academic.record_grade (exam-bar rule), views, cursor
--   fn_fee_balance    -> pkg_finance, demo
--
-- Grading scale (agreed for this project, out of 100):
--   A >=90 (4.0) | A- >=85 (3.7) | B+ >=80 (3.3) | B >=75 (3.0)
--   C+ >=70 (2.7) | C >=65 (2.4) | D >=50 (2.0) | F <50 (0.0)
--------------------------------------------------------------------------------
SET ECHO OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE

-- Letter grade for a total mark. DETERMINISTIC: same input -> same output.
CREATE OR REPLACE FUNCTION fn_letter_grade (p_total IN NUMBER)
  RETURN VARCHAR2 DETERMINISTIC
IS
BEGIN
  IF p_total IS NULL THEN
    RETURN NULL;                        -- marks incomplete -> no letter yet
  ELSIF p_total < 0 OR p_total > 100 THEN
    RAISE_APPLICATION_ERROR(-20020, 'Total mark must be between 0 and 100, got ' || p_total);
  END IF;

  RETURN CASE
           WHEN p_total >= 90 THEN 'A'
           WHEN p_total >= 85 THEN 'A-'
           WHEN p_total >= 80 THEN 'B+'
           WHEN p_total >= 75 THEN 'B'
           WHEN p_total >= 70 THEN 'C+'
           WHEN p_total >= 65 THEN 'C'
           WHEN p_total >= 50 THEN 'D'
           ELSE 'F'
         END;
END fn_letter_grade;
/

-- Quality points for a letter grade (4.0 scale).
CREATE OR REPLACE FUNCTION fn_grade_points (p_letter IN VARCHAR2)
  RETURN NUMBER DETERMINISTIC
IS
BEGIN
  RETURN CASE p_letter
           WHEN 'A'  THEN 4.0
           WHEN 'A-' THEN 3.7
           WHEN 'B+' THEN 3.3
           WHEN 'B'  THEN 3.0
           WHEN 'C+' THEN 2.7
           WHEN 'C'  THEN 2.4
           WHEN 'D'  THEN 2.0
           WHEN 'F'  THEN 0.0
           ELSE NULL
         END;
END fn_grade_points;
/

-- GPA = SUM(grade_points * credit_hours) / SUM(credit_hours)
-- over PUBLISHED results only (unpublished marks never affect a GPA).
-- p_semester_id NULL  -> cumulative GPA (all semesters)
-- Returns NULL when the student has no published results yet.
-- Raises -20001 if the student does not exist (exception handling example).
CREATE OR REPLACE FUNCTION fn_student_gpa (
  p_student_id  IN students.student_id%TYPE,
  p_semester_id IN semesters.semester_id%TYPE DEFAULT NULL
) RETURN NUMBER
IS
  v_dummy   students.student_id%TYPE;
  v_points  NUMBER;
  v_credits NUMBER;
BEGIN
  -- Validate the student; NO_DATA_FOUND is translated into a clear message
  SELECT student_id INTO v_dummy FROM students WHERE student_id = p_student_id;

  SELECT SUM(g.grade_points * c.credit_hours), SUM(c.credit_hours)
    INTO v_points, v_credits
    FROM grades g
    JOIN enrollments      e ON e.enrollment_id = g.enrollment_id
    JOIN course_offerings o ON o.offering_id   = e.offering_id
    JOIN courses          c ON c.course_id     = o.course_id
   WHERE e.student_id   = p_student_id
     AND g.is_published = 'Y'
     AND (p_semester_id IS NULL OR o.semester_id = p_semester_id);

  IF NVL(v_credits, 0) = 0 THEN
    RETURN NULL;
  END IF;
  RETURN ROUND(v_points / v_credits, 2);
EXCEPTION
  WHEN NO_DATA_FOUND THEN
    RAISE_APPLICATION_ERROR(-20001, 'Student ' || p_student_id || ' does not exist');
END fn_student_gpa;
/

-- Absence percentage of one enrollment over the sessions actually HELD so far.
-- ABSENT counts as absence; PRESENT, LATE and EXCUSED do not.
-- University rule used in this project: absence > 25% => barred from the final exam.
CREATE OR REPLACE FUNCTION fn_absence_pct (p_enrollment_id IN enrollments.enrollment_id%TYPE)
  RETURN NUMBER
IS
  v_held    NUMBER;
  v_absent  NUMBER;
BEGIN
  SELECT COUNT(*),
         COUNT(CASE WHEN a.status = 'ABSENT' THEN 1 END)
    INTO v_held, v_absent
    FROM attendance     a
    JOIN class_sessions cs ON cs.session_id = a.session_id AND cs.status = 'HELD'
   WHERE a.enrollment_id = p_enrollment_id;   -- sessions where attendance was taken

  IF v_held = 0 THEN
    RETURN 0;
  END IF;
  RETURN ROUND(100 * v_absent / v_held, 1);
END fn_absence_pct;
/

-- Outstanding balance (EGP) of a student for a semester; 0 if no invoice.
CREATE OR REPLACE FUNCTION fn_fee_balance (
  p_student_id  IN students.student_id%TYPE,
  p_semester_id IN semesters.semester_id%TYPE
) RETURN NUMBER
IS
  v_balance student_fees.balance%TYPE;
BEGIN
  SELECT balance INTO v_balance
    FROM student_fees
   WHERE student_id = p_student_id AND semester_id = p_semester_id;
  RETURN v_balance;
EXCEPTION
  WHEN NO_DATA_FOUND THEN
    RETURN 0;                           -- no invoice issued => nothing owed
END fn_fee_balance;
/

PROMPT Functions created.
