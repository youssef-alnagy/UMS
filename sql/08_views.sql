--------------------------------------------------------------------------------
-- 08_views.sql
-- RUN AS : UMS (FREEPDB1)
--
-- Read-only reporting views. They hide joins so demo queries stay short, and
-- they never store data (always up to date).
--------------------------------------------------------------------------------
SET ECHO OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE

-- Student directory with department and faculty
CREATE OR REPLACE VIEW v_student_directory AS
SELECT s.student_id, s.student_code, s.first_name || ' ' || s.last_name AS student_name,
       s.gender, s.email, s.study_level, s.status,
       d.dept_code, d.dept_name, f.faculty_code, f.faculty_name
  FROM students s
  JOIN departments d ON d.department_id = s.department_id
  JOIN faculties   f ON f.faculty_id    = d.faculty_id;

-- Every offering with its instructor, capacity, enrolled count and free seats
CREATE OR REPLACE VIEW v_offering_overview AS
SELECT o.offering_id, t.semester_code, c.course_code, c.course_title, o.section_no,
       c.credit_hours, i.first_name || ' ' || i.last_name AS instructor_name,
       o.capacity,
       (SELECT COUNT(*) FROM enrollments e
         WHERE e.offering_id = o.offering_id AND e.status <> 'DROPPED') AS enrolled,
       o.capacity - (SELECT COUNT(*) FROM enrollments e
                      WHERE e.offering_id = o.offering_id AND e.status <> 'DROPPED') AS seats_left,
       o.status
  FROM course_offerings o
  JOIN courses     c ON c.course_id     = o.course_id
  JOIN semesters   t ON t.semester_id   = o.semester_id
  JOIN instructors i ON i.instructor_id = o.instructor_id;

-- Weekly timetable (who teaches what, where and when)
CREATE OR REPLACE VIEW v_timetable AS
SELECT t.semester_code, sc.schedule_id, sc.day_of_week,
       CASE sc.day_of_week WHEN 'SAT' THEN 1 WHEN 'SUN' THEN 2 WHEN 'MON' THEN 3
                           WHEN 'TUE' THEN 4 WHEN 'WED' THEN 5 WHEN 'THU' THEN 6 END AS day_order,
       sc.start_time, sc.end_time, sc.session_type,
       r.room_code, c.course_code, o.section_no,
       i.first_name || ' ' || i.last_name AS instructor_name
  FROM schedules sc
  JOIN course_offerings o ON o.offering_id   = sc.offering_id
  JOIN courses          c ON c.course_id     = o.course_id
  JOIN semesters        t ON t.semester_id   = o.semester_id
  JOIN classrooms       r ON r.classroom_id  = sc.classroom_id
  JOIN instructors      i ON i.instructor_id = o.instructor_id;

-- Attendance summary per enrollment, with the exam-bar flag (absence > 25%)
CREATE OR REPLACE VIEW v_attendance_summary AS
SELECT e.enrollment_id, t.semester_code, s.student_code,
       s.first_name || ' ' || s.last_name AS student_name, c.course_code,
       COUNT(a.attendance_id)                                AS sessions_recorded,
       COUNT(CASE WHEN a.status = 'PRESENT' THEN 1 END)      AS present,
       COUNT(CASE WHEN a.status = 'LATE'    THEN 1 END)      AS late,
       COUNT(CASE WHEN a.status = 'EXCUSED' THEN 1 END)      AS excused,
       COUNT(CASE WHEN a.status = 'ABSENT'  THEN 1 END)      AS absent,
       fn_absence_pct(e.enrollment_id)                       AS absence_pct,
       CASE WHEN fn_absence_pct(e.enrollment_id) > 25 THEN 'Y' ELSE 'N' END AS barred
  FROM enrollments e
  JOIN students         s ON s.student_id  = e.student_id
  JOIN course_offerings o ON o.offering_id = e.offering_id
  JOIN courses          c ON c.course_id   = o.course_id
  JOIN semesters        t ON t.semester_id = o.semester_id
  JOIN attendance       a ON a.enrollment_id = e.enrollment_id
 GROUP BY e.enrollment_id, t.semester_code, s.student_code, s.first_name, s.last_name,
          c.course_code;

-- Marks of every enrollment (published or not)
CREATE OR REPLACE VIEW v_student_results AS
SELECT s.student_code, s.first_name || ' ' || s.last_name AS student_name,
       t.semester_code, c.course_code, c.course_title, c.credit_hours,
       g.coursework_mark, g.midterm_mark, g.final_mark, g.total_mark,
       g.letter_grade, g.grade_points, g.is_published,
       CASE WHEN g.total_mark IS NULL THEN 'IN PROGRESS'
            WHEN g.total_mark >= 50   THEN 'PASS'
            ELSE 'FAIL' END AS outcome
  FROM grades g
  JOIN enrollments      e ON e.enrollment_id = g.enrollment_id
  JOIN students         s ON s.student_id    = e.student_id
  JOIN course_offerings o ON o.offering_id   = e.offering_id
  JOIN courses          c ON c.course_id     = o.course_id
  JOIN semesters        t ON t.semester_id   = o.semester_id;

-- Cumulative GPA per student (published results only)
CREATE OR REPLACE VIEW v_student_gpa AS
SELECT s.student_code, s.first_name || ' ' || s.last_name AS student_name, d.dept_code,
       fn_student_gpa(s.student_id) AS cumulative_gpa,
       (SELECT NVL(SUM(c.credit_hours), 0)
          FROM grades g
          JOIN enrollments      e ON e.enrollment_id = g.enrollment_id
          JOIN course_offerings o ON o.offering_id   = e.offering_id
          JOIN courses          c ON c.course_id     = o.course_id
         WHERE e.student_id = s.student_id AND g.is_published = 'Y'
           AND g.grade_points > 0) AS credits_earned
  FROM students s
  JOIN departments d ON d.department_id = s.department_id;

-- Tuition invoice status per student and semester
CREATE OR REPLACE VIEW v_fee_status AS
SELECT s.student_code, s.first_name || ' ' || s.last_name AS student_name,
       t.semester_code, f.fee_id, f.tuition_amount, f.services_amount, f.discount_amount,
       f.total_amount, f.amount_paid, f.balance, f.status, f.due_date,
       (SELECT COUNT(*) FROM payments p WHERE p.fee_id = f.fee_id) AS payments_count
  FROM student_fees f
  JOIN students  s ON s.student_id  = f.student_id
  JOIN semesters t ON t.semester_id = f.semester_id;

PROMPT Views created.
