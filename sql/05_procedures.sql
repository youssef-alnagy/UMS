--------------------------------------------------------------------------------
-- 05_procedures.sql
-- RUN AS : UMS (FREEPDB1)
--
-- Stand-alone PROCEDURES:
--   sp_register_student        add a new student, generate the student code
--   sp_generate_semester_fees  issue tuition invoices for a semester
--
-- Transaction design: these procedures do NOT commit. The caller decides
-- whether the whole unit of work is committed or rolled back (this is what
-- lets 10_transactions_demo.sql combine them with SAVEPOINT/ROLLBACK).
--------------------------------------------------------------------------------
SET ECHO OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE

-- Registers a new student in a department and returns the generated
-- student_id and student_code (format: <admission year><4-digit serial>,
-- e.g. 20260041).
-- Exceptions handled:
--   NO_DATA_FOUND   -> -20021 unknown department code
--   DUP_VAL_ON_INDEX-> -20022 national ID or e-mail already registered
CREATE OR REPLACE PROCEDURE sp_register_student (
  p_first_name     IN  students.first_name%TYPE,
  p_last_name      IN  students.last_name%TYPE,
  p_national_id    IN  students.national_id%TYPE,
  p_gender         IN  students.gender%TYPE,
  p_date_of_birth  IN  students.date_of_birth%TYPE,
  p_email          IN  students.email%TYPE,
  p_phone          IN  students.phone%TYPE,
  p_dept_code      IN  departments.dept_code%TYPE,
  p_admission_year IN  students.admission_year%TYPE,
  o_student_id     OUT students.student_id%TYPE,
  o_student_code   OUT students.student_code%TYPE
)
IS
  v_department_id departments.department_id%TYPE;
  v_next_serial   NUMBER;
BEGIN
  SELECT department_id INTO v_department_id
    FROM departments WHERE dept_code = UPPER(p_dept_code);

  -- Next serial number within the admission year
  SELECT NVL(MAX(TO_NUMBER(SUBSTR(student_code, 5))), 0) + 1
    INTO v_next_serial
    FROM students
   WHERE student_code LIKE p_admission_year || '%';

  o_student_code := p_admission_year || LPAD(v_next_serial, 4, '0');

  INSERT INTO students (student_code, national_id, first_name, last_name, gender,
                        date_of_birth, email, phone, department_id,
                        admission_year, study_level, status)
  VALUES (o_student_code, p_national_id, p_first_name, p_last_name, UPPER(p_gender),
          p_date_of_birth, LOWER(p_email), p_phone, v_department_id,
          p_admission_year, 1, 'ACTIVE')
  RETURNING student_id INTO o_student_id;

  DBMS_OUTPUT.PUT_LINE('Registered student ' || o_student_code || ' (id ' || o_student_id || ')');
EXCEPTION
  WHEN NO_DATA_FOUND THEN
    RAISE_APPLICATION_ERROR(-20021, 'Department code "' || p_dept_code || '" does not exist');
  WHEN DUP_VAL_ON_INDEX THEN
    RAISE_APPLICATION_ERROR(-20022,
      'A student with national ID ' || p_national_id || ' or e-mail ' || p_email ||
      ' is already registered');
END sp_register_student;
/

-- Issues one invoice per ACTIVE student who has active enrollments in the
-- semester and does not yet have an invoice for it.
--   tuition  = registered credit hours * faculty credit_hour_fee
--   services = fixed services fee (library, labs, activities)
-- Uses a single set-based INSERT ... SELECT (faster and simpler than a loop).
CREATE OR REPLACE PROCEDURE sp_generate_semester_fees (
  p_semester_code IN  semesters.semester_code%TYPE,
  o_created       OUT NUMBER
)
IS
  c_services_fee CONSTANT NUMBER(10,2) := 2500;   -- EGP per semester
  c_payment_days CONSTANT PLS_INTEGER  := 30;     -- due date = start + 30 days
  v_semester     semesters%ROWTYPE;
BEGIN
  SELECT * INTO v_semester FROM semesters WHERE semester_code = UPPER(p_semester_code);

  INSERT INTO student_fees (student_id, semester_id, tuition_amount, services_amount,
                            discount_amount, amount_paid, issue_date, due_date)
  SELECT s.student_id,
         v_semester.semester_id,
         SUM(c.credit_hours) * f.credit_hour_fee,
         c_services_fee,
         0,
         0,
         v_semester.start_date,
         v_semester.start_date + c_payment_days
    FROM students s
    JOIN departments      d ON d.department_id = s.department_id
    JOIN faculties        f ON f.faculty_id    = d.faculty_id
    JOIN enrollments      e ON e.student_id    = s.student_id AND e.status <> 'DROPPED'
    JOIN course_offerings o ON o.offering_id   = e.offering_id
                           AND o.semester_id   = v_semester.semester_id
    JOIN courses          c ON c.course_id     = o.course_id
   WHERE s.status = 'ACTIVE'
     AND NOT EXISTS (SELECT 1 FROM student_fees x
                      WHERE x.student_id = s.student_id
                        AND x.semester_id = v_semester.semester_id)
   GROUP BY s.student_id, f.credit_hour_fee;

  o_created := SQL%ROWCOUNT;
  DBMS_OUTPUT.PUT_LINE(o_created || ' invoice(s) issued for ' || v_semester.semester_code);
EXCEPTION
  WHEN NO_DATA_FOUND THEN
    RAISE_APPLICATION_ERROR(-20024, 'Semester "' || p_semester_code || '" does not exist');
END sp_generate_semester_fees;
/

PROMPT Procedures created.
