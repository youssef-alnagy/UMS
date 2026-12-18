--------------------------------------------------------------------------------
-- 15_row_counts.sql — exact row count of every project table (demo step 1).
-- RUN AS : UMS. Counts are computed live with COUNT(*) (not optimizer stats).
--------------------------------------------------------------------------------
SET PAGESIZE 100
COLUMN table_name FORMAT A20
COLUMN row_count  FORMAT 999990
SELECT 'FACULTIES'        AS table_name, COUNT(*) AS row_count FROM faculties        UNION ALL
SELECT 'DEPARTMENTS',                    COUNT(*)              FROM departments      UNION ALL
SELECT 'SEMESTERS',                      COUNT(*)              FROM semesters        UNION ALL
SELECT 'CLASSROOMS',                     COUNT(*)              FROM classrooms       UNION ALL
SELECT 'INSTRUCTORS',                    COUNT(*)              FROM instructors      UNION ALL
SELECT 'STUDENTS',                       COUNT(*)              FROM students         UNION ALL
SELECT 'COURSES',                        COUNT(*)              FROM courses          UNION ALL
SELECT 'COURSE_OFFERINGS',               COUNT(*)              FROM course_offerings UNION ALL
SELECT 'SCHEDULES',                      COUNT(*)              FROM schedules        UNION ALL
SELECT 'ENROLLMENTS',                    COUNT(*)              FROM enrollments      UNION ALL
SELECT 'CLASS_SESSIONS',                 COUNT(*)              FROM class_sessions   UNION ALL
SELECT 'ATTENDANCE',                     COUNT(*)              FROM attendance       UNION ALL
SELECT 'GRADES',                         COUNT(*)              FROM grades           UNION ALL
SELECT 'GRADE_AUDIT',                    COUNT(*)              FROM grade_audit      UNION ALL
SELECT 'STUDENT_FEES',                   COUNT(*)              FROM student_fees     UNION ALL
SELECT 'PAYMENTS',                       COUNT(*)              FROM payments;
