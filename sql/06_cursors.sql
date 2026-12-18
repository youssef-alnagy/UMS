--------------------------------------------------------------------------------
-- 06_cursors.sql
-- RUN AS : UMS (FREEPDB1)
--
-- Procedures built around EXPLICIT CURSORS (declared, OPENed, FETCHed, CLOSEd
-- by our code — as opposed to implicit cursors Oracle creates for every SQL).
--
--   sp_print_transcript      two explicit cursors, one with a PARAMETER,
--                            OPEN / FETCH / CLOSE, %NOTFOUND, %ROWCOUNT, %ROWTYPE
--   sp_report_exam_bar       explicit cursor with parameter, cursor FOR loop
--   sp_close_full_offerings  cursor FOR UPDATE + UPDATE ... WHERE CURRENT OF
--
-- Run with SET SERVEROUTPUT ON to see the printed output.
--------------------------------------------------------------------------------
SET ECHO OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE

-- Official transcript of one student: every semester, every course, semester
-- GPA and cumulative GPA (published results only).
CREATE OR REPLACE PROCEDURE sp_print_transcript (p_student_code IN students.student_code%TYPE)
IS
  -- Cursor 1: the semesters in which the student has published results
  CURSOR c_semesters (cp_student_id NUMBER) IS
    SELECT DISTINCT t.semester_id, t.semester_code, t.start_date
      FROM enrollments e
      JOIN course_offerings o ON o.offering_id   = e.offering_id
      JOIN semesters        t ON t.semester_id   = o.semester_id
      JOIN grades           g ON g.enrollment_id = e.enrollment_id AND g.is_published = 'Y'
     WHERE e.student_id = cp_student_id
     ORDER BY t.start_date;

  -- Cursor 2 (parameterised): the courses of one student in one semester
  CURSOR c_courses (cp_student_id NUMBER, cp_semester_id NUMBER) IS
    SELECT c.course_code, c.course_title, c.credit_hours,
           g.total_mark, g.letter_grade, g.grade_points
      FROM enrollments e
      JOIN course_offerings o ON o.offering_id   = e.offering_id
      JOIN courses          c ON c.course_id     = o.course_id
      JOIN grades           g ON g.enrollment_id = e.enrollment_id
     WHERE e.student_id  = cp_student_id
       AND o.semester_id = cp_semester_id
       AND g.is_published = 'Y'
     ORDER BY c.course_code;

  v_student  students%ROWTYPE;
  r_sem      c_semesters%ROWTYPE;
  r_course   c_courses%ROWTYPE;
  v_credits  NUMBER;
BEGIN
  SELECT * INTO v_student FROM students WHERE student_code = p_student_code;

  DBMS_OUTPUT.PUT_LINE('==============================================================');
  DBMS_OUTPUT.PUT_LINE('TRANSCRIPT  ' || v_student.student_code || '  ' ||
                       v_student.first_name || ' ' || v_student.last_name);
  DBMS_OUTPUT.PUT_LINE('==============================================================');

  OPEN c_semesters(v_student.student_id);
  LOOP
    FETCH c_semesters INTO r_sem;
    EXIT WHEN c_semesters%NOTFOUND;

    DBMS_OUTPUT.PUT_LINE(CHR(10) || 'Semester ' || r_sem.semester_code);
    DBMS_OUTPUT.PUT_LINE(RPAD('  Code', 10) || RPAD('Title', 38) || RPAD('Cr', 4) ||
                         RPAD('Total', 8) || 'Grade');
    v_credits := 0;

    OPEN c_courses(v_student.student_id, r_sem.semester_id);
    LOOP
      FETCH c_courses INTO r_course;
      EXIT WHEN c_courses%NOTFOUND;
      v_credits := v_credits + r_course.credit_hours;
      DBMS_OUTPUT.PUT_LINE('  ' || RPAD(r_course.course_code, 8) ||
                           RPAD(SUBSTR(r_course.course_title, 1, 36), 38) ||
                           RPAD(r_course.credit_hours, 4) ||
                           RPAD(TO_CHAR(r_course.total_mark, 'FM990.00'), 8) ||
                           r_course.letter_grade);
    END LOOP;
    DBMS_OUTPUT.PUT_LINE('  Courses: ' || c_courses%ROWCOUNT || '   Credits: ' || v_credits ||
                         '   Semester GPA: ' ||
                         TO_CHAR(fn_student_gpa(v_student.student_id, r_sem.semester_id), 'FM0.00'));
    CLOSE c_courses;
  END LOOP;

  IF c_semesters%ROWCOUNT = 0 THEN
    DBMS_OUTPUT.PUT_LINE('No published results yet.');
  ELSE
    DBMS_OUTPUT.PUT_LINE(CHR(10) || 'CUMULATIVE GPA: ' ||
                         TO_CHAR(fn_student_gpa(v_student.student_id), 'FM0.00'));
  END IF;
  CLOSE c_semesters;
EXCEPTION
  WHEN NO_DATA_FOUND THEN
    RAISE_APPLICATION_ERROR(-20001, 'Student "' || p_student_code || '" does not exist');
  WHEN OTHERS THEN
    -- Always release cursors before re-raising an unexpected error
    IF c_courses%ISOPEN   THEN CLOSE c_courses;   END IF;
    IF c_semesters%ISOPEN THEN CLOSE c_semesters; END IF;
    RAISE;
END sp_print_transcript;
/

-- Lists students whose absence exceeds the allowed limit in a semester and who
-- are therefore barred from the final exam (رسوب بسبب الغياب / حرمان).
CREATE OR REPLACE PROCEDURE sp_report_exam_bar (
  p_semester_code IN semesters.semester_code%TYPE,
  p_max_absence   IN NUMBER DEFAULT 25          -- percent
)
IS
  CURSOR c_at_risk (cp_semester_code VARCHAR2, cp_limit NUMBER) IS
    SELECT s.student_code, s.first_name || ' ' || s.last_name AS student_name,
           c.course_code, fn_absence_pct(e.enrollment_id) AS absence_pct
      FROM enrollments e
      JOIN students         s ON s.student_id  = e.student_id
      JOIN course_offerings o ON o.offering_id = e.offering_id
      JOIN courses          c ON c.course_id   = o.course_id
      JOIN semesters        t ON t.semester_id = o.semester_id
     WHERE t.semester_code = cp_semester_code
       AND e.status <> 'DROPPED'
       AND fn_absence_pct(e.enrollment_id) > cp_limit
     ORDER BY absence_pct DESC, s.student_code;

  v_count PLS_INTEGER := 0;
BEGIN
  DBMS_OUTPUT.PUT_LINE('Students barred from final exams in ' || p_semester_code ||
                       ' (absence > ' || p_max_absence || '%)');
  FOR r IN c_at_risk(UPPER(p_semester_code), p_max_absence) LOOP
    v_count := v_count + 1;
    DBMS_OUTPUT.PUT_LINE('  ' || RPAD(r.student_code, 10) || RPAD(r.student_name, 28) ||
                         RPAD(r.course_code, 8) || TO_CHAR(r.absence_pct, 'FM990.0') || '%');
  END LOOP;
  DBMS_OUTPUT.PUT_LINE('Total: ' || v_count);
END sp_report_exam_bar;
/

-- Closes registration for every OPEN offering of a semester that is full.
-- FOR UPDATE locks exactly the rows the cursor reads, and WHERE CURRENT OF
-- updates the row just fetched (no second lookup by key needed).
CREATE OR REPLACE PROCEDURE sp_close_full_offerings (
  p_semester_code IN  semesters.semester_code%TYPE,
  o_closed        OUT NUMBER
)
IS
  CURSOR c_open (cp_semester_code VARCHAR2) IS
    SELECT o.offering_id, o.capacity, c.course_code, o.section_no
      FROM course_offerings o
      JOIN courses   c ON c.course_id   = o.course_id
      JOIN semesters t ON t.semester_id = o.semester_id
     WHERE t.semester_code = cp_semester_code
       AND o.status = 'OPEN'
       FOR UPDATE OF o.status;

  v_active NUMBER;
BEGIN
  o_closed := 0;
  FOR r IN c_open(UPPER(p_semester_code)) LOOP
    SELECT COUNT(*) INTO v_active
      FROM enrollments
     WHERE offering_id = r.offering_id AND status <> 'DROPPED';

    IF v_active >= r.capacity THEN
      UPDATE course_offerings SET status = 'CLOSED' WHERE CURRENT OF c_open;
      o_closed := o_closed + 1;
      DBMS_OUTPUT.PUT_LINE('Closed ' || r.course_code || ' section ' || r.section_no ||
                           ' (' || v_active || '/' || r.capacity || ')');
    END IF;
  END LOOP;
  DBMS_OUTPUT.PUT_LINE(o_closed || ' offering(s) closed.');
END sp_close_full_offerings;
/

PROMPT Cursor procedures created.
