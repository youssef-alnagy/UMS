--------------------------------------------------------------------------------
-- 02_constraints_indexes.sql
-- RUN AS : UMS (FREEPDB1)
--
-- Naming convention:  fk_<child>_<parent>, uq_<table>_<cols>, ck_<table>_<rule>,
--                     ix_<table>_<cols>
-- Foreign keys use the default ON DELETE NO ACTION (restrict): academic and
-- financial history must never disappear silently because a parent row was
-- deleted. Deleting a student who has enrollments/payments is rejected.
--------------------------------------------------------------------------------
SET ECHO OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE

------------------------------------------------------------------ FACULTIES
ALTER TABLE faculties ADD (
  CONSTRAINT uq_faculties_code UNIQUE (faculty_code),
  CONSTRAINT uq_faculties_name UNIQUE (faculty_name),
  CONSTRAINT ck_faculties_year CHECK (established_year BETWEEN 1900 AND 2100),
  CONSTRAINT ck_faculties_fee  CHECK (credit_hour_fee > 0)
);

------------------------------------------------------------------ DEPARTMENTS
ALTER TABLE departments ADD (
  CONSTRAINT fk_departments_faculty FOREIGN KEY (faculty_id) REFERENCES faculties (faculty_id),
  CONSTRAINT uq_departments_code    UNIQUE (dept_code),
  CONSTRAINT uq_departments_name    UNIQUE (faculty_id, dept_name)
);

------------------------------------------------------------------ SEMESTERS
ALTER TABLE semesters ADD (
  CONSTRAINT uq_semesters_code   UNIQUE (semester_code),
  CONSTRAINT uq_semesters_term   UNIQUE (academic_year, term),
  CONSTRAINT ck_semesters_term   CHECK (term IN ('FALL','SPRING','SUMMER')),
  CONSTRAINT ck_semesters_status CHECK (status IN ('PLANNED','OPEN','IN_PROGRESS','COMPLETED')),
  CONSTRAINT ck_semesters_dates  CHECK (end_date > start_date),
  CONSTRAINT ck_semesters_year   CHECK (REGEXP_LIKE(academic_year, '^[0-9]{4}/[0-9]{4}$'))
);

------------------------------------------------------------------ CLASSROOMS
ALTER TABLE classrooms ADD (
  CONSTRAINT uq_classrooms_code     UNIQUE (room_code),
  CONSTRAINT ck_classrooms_capacity CHECK (capacity BETWEEN 1 AND 500),
  CONSTRAINT ck_classrooms_floor    CHECK (floor_no BETWEEN 0 AND 20),
  CONSTRAINT ck_classrooms_type     CHECK (room_type IN ('LECTURE_HALL','CLASSROOM','LAB'))
);

------------------------------------------------------------------ STUDENTS
ALTER TABLE students ADD (
  CONSTRAINT fk_students_department FOREIGN KEY (department_id) REFERENCES departments (department_id),
  CONSTRAINT uq_students_code   UNIQUE (student_code),
  CONSTRAINT uq_students_nid    UNIQUE (national_id),
  CONSTRAINT uq_students_email  UNIQUE (email),
  CONSTRAINT ck_students_nid    CHECK (REGEXP_LIKE(national_id, '^[0-9]{14}$')),
  CONSTRAINT ck_students_gender CHECK (gender IN ('M','F')),
  CONSTRAINT ck_students_email  CHECK (REGEXP_LIKE(email, '^[^@ ]+@[^@ ]+\.[a-z]{2,}$')),
  CONSTRAINT ck_students_level  CHECK (study_level BETWEEN 1 AND 4),
  CONSTRAINT ck_students_status CHECK (status IN ('ACTIVE','SUSPENDED','GRADUATED','WITHDRAWN')),
  CONSTRAINT ck_students_adm    CHECK (admission_year BETWEEN 2000 AND 2100)
);

------------------------------------------------------------------ INSTRUCTORS
ALTER TABLE instructors ADD (
  CONSTRAINT fk_instructors_department FOREIGN KEY (department_id) REFERENCES departments (department_id),
  CONSTRAINT uq_instructors_code   UNIQUE (staff_code),
  CONSTRAINT uq_instructors_email  UNIQUE (email),
  CONSTRAINT ck_instructors_rank   CHECK (academic_rank IN ('PROFESSOR','ASSOC_PROFESSOR','ASST_PROFESSOR','LECTURER','TEACHING_ASSISTANT')),
  CONSTRAINT ck_instructors_salary CHECK (monthly_salary > 0),
  CONSTRAINT ck_instructors_email  CHECK (REGEXP_LIKE(email, '^[^@ ]+@[^@ ]+\.[a-z]{2,}$')),
  CONSTRAINT ck_instructors_status CHECK (status IN ('ACTIVE','ON_LEAVE','RETIRED'))
);

------------------------------------------------------------------ COURSES
ALTER TABLE courses ADD (
  CONSTRAINT fk_courses_department FOREIGN KEY (department_id) REFERENCES departments (department_id),
  CONSTRAINT uq_courses_code    UNIQUE (course_code),
  CONSTRAINT ck_courses_credits CHECK (credit_hours BETWEEN 1 AND 6),
  CONSTRAINT ck_courses_level   CHECK (course_level BETWEEN 1 AND 4)
);

------------------------------------------------------------------ COURSE_OFFERINGS
ALTER TABLE course_offerings ADD (
  CONSTRAINT fk_offerings_course     FOREIGN KEY (course_id)     REFERENCES courses (course_id),
  CONSTRAINT fk_offerings_semester   FOREIGN KEY (semester_id)   REFERENCES semesters (semester_id),
  CONSTRAINT fk_offerings_instructor FOREIGN KEY (instructor_id) REFERENCES instructors (instructor_id),
  CONSTRAINT uq_offerings_section    UNIQUE (course_id, semester_id, section_no),
  CONSTRAINT ck_offerings_capacity   CHECK (capacity BETWEEN 1 AND 500),
  CONSTRAINT ck_offerings_section    CHECK (section_no BETWEEN 1 AND 20),
  CONSTRAINT ck_offerings_status     CHECK (status IN ('OPEN','CLOSED','CANCELLED'))
);

------------------------------------------------------------------ ENROLLMENTS
ALTER TABLE enrollments ADD (
  CONSTRAINT fk_enrollments_student  FOREIGN KEY (student_id)  REFERENCES students (student_id),
  CONSTRAINT fk_enrollments_offering FOREIGN KEY (offering_id) REFERENCES course_offerings (offering_id),
  -- Business rule: a student cannot register twice for the same offering
  CONSTRAINT uq_enrollments_student_offering UNIQUE (student_id, offering_id),
  CONSTRAINT ck_enrollments_status   CHECK (status IN ('ENROLLED','DROPPED','COMPLETED'))
);

------------------------------------------------------------------ SCHEDULES
ALTER TABLE schedules ADD (
  CONSTRAINT fk_schedules_offering  FOREIGN KEY (offering_id)  REFERENCES course_offerings (offering_id),
  CONSTRAINT fk_schedules_classroom FOREIGN KEY (classroom_id) REFERENCES classrooms (classroom_id),
  CONSTRAINT uq_schedules_slot      UNIQUE (offering_id, day_of_week, start_time),
  CONSTRAINT ck_schedules_day       CHECK (day_of_week IN ('SAT','SUN','MON','TUE','WED','THU')),
  CONSTRAINT ck_schedules_start_fmt CHECK (REGEXP_LIKE(start_time, '^([01][0-9]|2[0-3]):[0-5][0-9]$')),
  CONSTRAINT ck_schedules_end_fmt   CHECK (REGEXP_LIKE(end_time,   '^([01][0-9]|2[0-3]):[0-5][0-9]$')),
  CONSTRAINT ck_schedules_order     CHECK (end_time > start_time),
  CONSTRAINT ck_schedules_hours     CHECK (start_time >= '08:00' AND end_time <= '20:00'),
  CONSTRAINT ck_schedules_type      CHECK (session_type IN ('LECTURE','LAB','TUTORIAL'))
);

------------------------------------------------------------------ CLASS_SESSIONS
ALTER TABLE class_sessions ADD (
  CONSTRAINT fk_sessions_schedule FOREIGN KEY (schedule_id) REFERENCES schedules (schedule_id),
  CONSTRAINT uq_sessions_date     UNIQUE (schedule_id, session_date),
  CONSTRAINT ck_sessions_status   CHECK (status IN ('HELD','CANCELLED'))
);

------------------------------------------------------------------ ATTENDANCE
ALTER TABLE attendance ADD (
  CONSTRAINT fk_attendance_session    FOREIGN KEY (session_id)    REFERENCES class_sessions (session_id),
  CONSTRAINT fk_attendance_enrollment FOREIGN KEY (enrollment_id) REFERENCES enrollments (enrollment_id),
  -- Business rule: one attendance record per student per session
  CONSTRAINT uq_attendance_session_enr UNIQUE (session_id, enrollment_id),
  CONSTRAINT ck_attendance_status     CHECK (status IN ('PRESENT','ABSENT','LATE','EXCUSED')),
  CONSTRAINT ck_attendance_late       CHECK ( (status = 'LATE' AND minutes_late BETWEEN 1 AND 90)
                                           OR (status <> 'LATE' AND minutes_late = 0) )
);

------------------------------------------------------------------ GRADES
ALTER TABLE grades ADD (
  CONSTRAINT fk_grades_enrollment  FOREIGN KEY (enrollment_id) REFERENCES enrollments (enrollment_id),
  CONSTRAINT uq_grades_enrollment  UNIQUE (enrollment_id),               -- 1:1 with enrollment
  CONSTRAINT ck_grades_coursework  CHECK (coursework_mark BETWEEN 0 AND 30),
  CONSTRAINT ck_grades_midterm     CHECK (midterm_mark    BETWEEN 0 AND 20),
  CONSTRAINT ck_grades_final       CHECK (final_mark      BETWEEN 0 AND 50),
  CONSTRAINT ck_grades_letter      CHECK (letter_grade IN ('A','A-','B+','B','C+','C','D','F')),
  CONSTRAINT ck_grades_points      CHECK (grade_points BETWEEN 0 AND 4),
  CONSTRAINT ck_grades_published   CHECK (is_published IN ('Y','N')),
  -- A result can only be published when it is complete
  CONSTRAINT ck_grades_publish_complete CHECK (
        is_published = 'N'
     OR (final_mark IS NOT NULL AND letter_grade IS NOT NULL AND published_at IS NOT NULL))
);

------------------------------------------------------------------ GRADE_AUDIT
-- Intentionally NO foreign key to GRADES: audit history must survive even if
-- the audited grade row is later deleted.
ALTER TABLE grade_audit ADD (
  CONSTRAINT ck_grade_audit_action CHECK (action IN ('UPDATE','DELETE'))
);

------------------------------------------------------------------ STUDENT_FEES
ALTER TABLE student_fees ADD (
  CONSTRAINT fk_fees_student  FOREIGN KEY (student_id)  REFERENCES students (student_id),
  CONSTRAINT fk_fees_semester FOREIGN KEY (semester_id) REFERENCES semesters (semester_id),
  CONSTRAINT uq_fees_student_semester UNIQUE (student_id, semester_id),
  CONSTRAINT ck_fees_amounts  CHECK (tuition_amount >= 0 AND services_amount >= 0 AND discount_amount >= 0),
  CONSTRAINT ck_fees_discount CHECK (discount_amount <= tuition_amount + services_amount),
  -- No overpayment, no negative paid amount
  CONSTRAINT ck_fees_paid     CHECK (amount_paid BETWEEN 0 AND total_amount),
  CONSTRAINT ck_fees_status   CHECK (status IN ('UNPAID','PARTIAL','PAID')),
  -- Data-consistency rule: the status must always agree with the amounts
  CONSTRAINT ck_fees_status_consistent CHECK (
        (status = 'UNPAID'  AND amount_paid = 0 AND total_amount > 0)
     OR (status = 'PARTIAL' AND amount_paid > 0 AND amount_paid < total_amount)
     OR (status = 'PAID'    AND amount_paid = total_amount)),
  CONSTRAINT ck_fees_dates    CHECK (due_date >= issue_date)
);

------------------------------------------------------------------ PAYMENTS
ALTER TABLE payments ADD (
  CONSTRAINT fk_payments_fee       FOREIGN KEY (fee_id) REFERENCES student_fees (fee_id),
  CONSTRAINT uq_payments_reference UNIQUE (reference_no),
  CONSTRAINT ck_payments_amount    CHECK (amount > 0),
  CONSTRAINT ck_payments_method    CHECK (method IN ('CASH','CARD','BANK_TRANSFER','FAWRY','INSTAPAY'))
);

--------------------------------------------------------------------------------
-- INDEXES
-- Oracle automatically indexes every PRIMARY KEY and UNIQUE constraint.
-- We add an index only where a foreign key or a frequent lookup is NOT already
-- the leading column of such an index. Reasons:
--   (a) join / filter performance for the listed queries, and
--   (b) unindexed foreign keys make Oracle lock the WHOLE child table when a
--       parent key is deleted/updated — indexing FKs avoids that.
-- Not indexed on purpose (already covered by a unique index's leading column):
--   departments.faculty_id, course_offerings.course_id, enrollments.student_id,
--   schedules.offering_id, class_sessions.schedule_id, attendance.session_id,
--   grades.enrollment_id, student_fees.student_id.
--------------------------------------------------------------------------------
-- students per department
CREATE INDEX ix_students_department ON students (department_id);
-- staff per department
CREATE INDEX ix_instructors_department ON instructors (department_id);
-- catalogue per department
CREATE INDEX ix_courses_department ON courses (department_id);
-- "what is offered this term"
CREATE INDEX ix_offerings_semester ON course_offerings (semester_id);
-- teaching load, clash check
CREATE INDEX ix_offerings_instructor ON course_offerings (instructor_id);
-- capacity counting (hot path)
CREATE INDEX ix_enrollments_offering ON enrollments (offering_id, status);
-- room clash detection
CREATE INDEX ix_schedules_room_day ON schedules (classroom_id, day_of_week);
-- attendance % per student/course
CREATE INDEX ix_attendance_enrollment ON attendance (enrollment_id);
-- fee reports per term
CREATE INDEX ix_fees_semester ON student_fees (semester_id);
-- payments of an invoice
CREATE INDEX ix_payments_fee ON payments (fee_id);

-- NOTE: in SQL*Plus a ';' ends a statement only if it is the LAST thing on the
-- line, so the comments above are on their own lines (a trailing '-- ...' after
-- the ';' would silently stop the statement from running).
PROMPT Constraints and indexes created.
