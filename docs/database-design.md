# Database Design — University Management System (Group 22)

Target: **Oracle AI Database 26ai Free (23.26), linux/arm64**. The SQL avoids 23ai-only
syntax, so the scripts also run on Oracle 19c/21c.
Schema owner: **UMS**, which keeps its data in its own tablespace, `UMS_DATA`.
Diagram: [`ERD.png`](ERD.png) / [`ERD.drawio`](ERD.drawio). Both are generated from the live data dictionary.

## 1. Entities and what they store

| # | Table | One row is… | Natural (business) key | Main attributes |
|---|---|---|---|---|
| 1 | `FACULTIES` | a faculty (college) | `faculty_code` | name, dean, established year, **credit_hour_fee** (EGP) |
| 2 | `DEPARTMENTS` | an academic department | `dept_code` | faculty, name, office, phone |
| 3 | `STUDENTS` | a student | `student_code`, `national_id`, `email` | name, gender, birth date, department, admission year, level, status |
| 4 | `INSTRUCTORS` | a teaching staff member | `staff_code`, `email` | name, academic rank, hire date, monthly salary, department, status |
| 5 | `COURSES` | a catalogue course (exists once) | `course_code` | title, credit hours, level, owning department |
| 6 | `SEMESTERS` | an academic term | `semester_code`, (`academic_year`,`term`) | start/end dates, status |
| 7 | `CLASSROOMS` | a room | `room_code` | building, floor, capacity, type (hall/classroom/lab) |
| 8 | `COURSE_OFFERINGS` | a course taught in one semester & section | (`course_id`,`semester_id`,`section_no`) | instructor, capacity, status |
| 9 | `ENROLLMENTS` | a student registered in an offering | (`student_id`,`offering_id`) | date, status ENROLLED/DROPPED/COMPLETED |
| 10 | `SCHEDULES` | a weekly timetable slot | (`offering_id`,`day`,`start_time`) | classroom, day, start/end time, type |
| 11 | `CLASS_SESSIONS` | one dated meeting of a slot | (`schedule_id`,`session_date`) | topic, status HELD/CANCELLED |
| 12 | `ATTENDANCE` | a student's attendance at a session | (`session_id`,`enrollment_id`) | status PRESENT/ABSENT/LATE/EXCUSED, minutes late |
| 13 | `GRADES` | the marks of one enrollment (1:1) | `enrollment_id` | coursework /30, midterm /20, final /50, **total (virtual)**, letter, points, published |
| 14 | `GRADE_AUDIT` | one change to a grade | — | old/new total and letter, who, when |
| 15 | `STUDENT_FEES` | a tuition invoice (student × semester) | (`student_id`,`semester_id`) | tuition, services, discount, **total & balance (virtual)**, paid, status |
| 16 | `PAYMENTS` | one payment/installment | `reference_no` | invoice, amount, date, method |

Brief tables → implemented tables: every table proposed in brief §4 exists.
Three tables were added, each because the model needed it:

- `COURSE_OFFERINGS` separates the course catalogue from the semester-specific offering, as the brief asks.
- `CLASS_SESSIONS` gives attendance a precise, dated session to refer to.
- `GRADE_AUDIT` records every change to a grade (for accountability).

## 2. Relationships and cardinalities

Read "PARENT verb CHILD". Every relationship is implemented as a FOREIGN KEY on the child.

| Relationship | Parent → Child | Cardinality | Parent side | FK (child column) |
|---|---|---|---|---|
| has | FACULTIES → DEPARTMENTS | 1 : N | mandatory | `departments.faculty_id` |
| has majors | DEPARTMENTS → STUDENTS | 1 : N | mandatory | `students.department_id` |
| employs | DEPARTMENTS → INSTRUCTORS | 1 : N | mandatory | `instructors.department_id` |
| owns | DEPARTMENTS → COURSES | 1 : N | mandatory | `courses.department_id` |
| offered as | COURSES → COURSE_OFFERINGS | 1 : N | mandatory | `course_offerings.course_id` |
| contains | SEMESTERS → COURSE_OFFERINGS | 1 : N | mandatory | `course_offerings.semester_id` |
| teaches | INSTRUCTORS → COURSE_OFFERINGS | 1 : N | mandatory | `course_offerings.instructor_id` |
| registers | STUDENTS → ENROLLMENTS | 1 : N | mandatory | `enrollments.student_id` |
| has | COURSE_OFFERINGS → ENROLLMENTS | 1 : N | mandatory | `enrollments.offering_id` |
| timetabled as | COURSE_OFFERINGS → SCHEDULES | 1 : N | mandatory | `schedules.offering_id` |
| hosts | CLASSROOMS → SCHEDULES | 1 : N | mandatory | `schedules.classroom_id` |
| held as | SCHEDULES → CLASS_SESSIONS | 1 : N | mandatory | `class_sessions.schedule_id` |
| records | CLASS_SESSIONS → ATTENDANCE | 1 : N | mandatory | `attendance.session_id` |
| tracked by | ENROLLMENTS → ATTENDANCE | 1 : N | mandatory | `attendance.enrollment_id` |
| graded by | ENROLLMENTS → GRADES | **1 : 1** (0..1) | mandatory | `grades.enrollment_id` (UNIQUE) |
| billed | STUDENTS → STUDENT_FEES | 1 : N | mandatory | `student_fees.student_id` |
| bills | SEMESTERS → STUDENT_FEES | 1 : N | mandatory | `student_fees.semester_id` |
| settled by | STUDENT_FEES → PAYMENTS | 1 : N | mandatory | `payments.fee_id` |

**Many-to-many relationships are resolved by associative tables:**

- STUDENTS ↔ COURSE_OFFERINGS is resolved by `ENROLLMENTS`.
- STUDENTS ↔ SEMESTERS (billing) is resolved by `STUDENT_FEES`.
- ENROLLMENTS ↔ CLASS_SESSIONS (attendance) is resolved by `ATTENDANCE`.

`GRADE_AUDIT` deliberately has **no** foreign key. Audit history must survive even if the grade row it describes is deleted.

## 3. Keys

- **Primary keys:** each table has a surrogate `NUMBER` key using `GENERATED BY DEFAULT ON NULL AS IDENTITY`. Surrogate keys are short and stable, and they never change even if a business code does. "By default" lets the seed script insert fixed IDs so the data is deterministic. Afterwards, `START WITH LIMIT VALUE` moves each identity counter past the highest ID.
- **Alternate keys:** every natural key in §1 is protected by a `UNIQUE` constraint.
- **Foreign keys:** 18 FKs, all `ON DELETE NO ACTION` (restrict). Deleting a department that still has students, or a student who has payments, is rejected, so history can't vanish silently.

## 4. Business rules and where they are enforced

| Rule | Enforcement | Error |
|---|---|---|
| No duplicate registration | `UNIQUE(student_id, offering_id)` + check in `pkg_enrollment` | ORA-00001 / -20005 |
| Offering capacity never exceeded | `pkg_enrollment` (row lock + count) + statement trigger `trg_enrollments_capacity` | -20004 |
| Capacity can't be cut below current enrollment | trigger `trg_offerings_capacity_guard` | -20004 |
| Only ACTIVE students; only OPEN offerings in OPEN/IN_PROGRESS terms | `pkg_enrollment` | -20017 / -20003 |
| Max 18 credit hours per student per semester | `pkg_enrollment` | -20006 |
| No room double-booking; no instructor double-booking; room big enough | statement trigger `trg_schedules_clash` | -20007 / -20008 / -20009 |
| Times valid `HH24:MI`, end > start, between 08:00 and 20:00, weekday Sat–Thu | CHECK constraints | ORA-02290 |
| A session falls on its slot's weekday and inside the semester | trigger `trg_sessions_bi_validate` | -20011 |
| One attendance record per student per session | `UNIQUE(session_id, enrollment_id)` + `pkg_academic` | ORA-00001 / -20019 |
| Attendance only for the session's own course; not if dropped; not for cancelled sessions | trigger `trg_attendance_bi_validate` | -20010 / -20011 |
| LATE ⇔ minutes_late > 0 | CHECK `ck_attendance_late` | ORA-02290 |
| Mark ranges: coursework 0–30, midterm 0–20, final 0–50 | CHECK constraints | ORA-02290 |
| Total = sum of the components (always correct) | virtual column `total_mark` | — |
| Letter/points follow the grade scale | trigger `trg_grades_bi_letter` → `fn_letter_grade` | — |
| Absence > 25 % ⇒ barred from the final exam | `pkg_academic.record_grade` (`fn_absence_pct`) | -20013 |
| Only complete results can be published; published results are frozen | CHECK `ck_grades_publish_complete` + `pkg_academic` | ORA-02290 / -20016 / -20012 |
| Every grade change is logged | trigger `trg_grades_audit` | — |
| Invoice total & balance always consistent | virtual columns `total_amount`, `balance` | — |
| No overpayment; amount > 0; unique receipt reference | trigger `trg_payments_sync_fee` (with row lock), CHECKs, UNIQUE | -20014 / ORA-02290 |
| amount_paid = Σ payments; status UNPAID/PARTIAL/PAID matches the amounts | triggers `trg_payments_sync_fee` + `trg_fees_bi_status` + CHECK `ck_fees_status_consistent` | ORA-02290 |
| Tuition = registered credit hours × faculty rate + 2,500 EGP services | `sp_generate_semester_fees` | — |

### Application error codes (`ums_errors` package)

| Code | Exception | Meaning |
|---|---|---|
| -20001 | `e_student_not_found` | student does not exist |
| -20002 | `e_offering_not_found` | course offering does not exist |
| -20003 | `e_offering_not_open` | offering/semester closed for registration |
| -20004 | `e_offering_full` | capacity reached / would be exceeded |
| -20005 | `e_already_enrolled` | duplicate registration |
| -20006 | `e_credit_limit` | more than 18 credit hours |
| -20007 | `e_room_clash` | room double-booked |
| -20008 | `e_instructor_clash` | instructor double-booked |
| -20009 | `e_room_too_small` | room capacity < offering capacity |
| -20010 | `e_attendance_mismatch` | student not in that course / dropped |
| -20011 | `e_invalid_session` | wrong weekday, outside semester, cancelled |
| -20012 | `e_result_published` | published result cannot change |
| -20013 | `e_barred_from_exam` | absence above 25 % |
| -20014 | `e_invalid_payment` | non-positive, overpayment or duplicate reference |
| -20015 | `e_invoice_not_found` | no invoice for that student/semester |
| -20016 | `e_results_incomplete` | cannot publish incomplete marks |
| -20017 | `e_student_not_active` | suspended / withdrawn / graduated |
| -20018 | `e_enrollment_not_found` | enrollment missing or not active |
| -20019 | `e_duplicate_attendance` | attendance already recorded |
| -20020 | — | total mark outside 0–100 (`fn_letter_grade`) |
| -20021 | — | unknown department code (`sp_register_student`) |
| -20022 | — | duplicate national ID / e-mail (`sp_register_student`) |
| -20024 | — | unknown semester (`sp_generate_semester_fees`) |

## 5. Data types

| Kind | Type | Why |
|---|---|---|
| Surrogate keys | `NUMBER(6..12)` identity | sized to the table's expected growth |
| Money (EGP) | `NUMBER(10,2)` | exact decimal arithmetic; never `FLOAT` for money |
| Marks | `NUMBER(5,2)` | allows half marks (e.g. 27.5) |
| Dates | `DATE` | date literals `DATE 'YYYY-MM-DD'`, never implicit conversion |
| Audit time | `TIMESTAMP` | fractional seconds for ordering |
| Codes / flags | `VARCHAR2`/`CHAR` + `CHECK (… IN (…))` | readable values, enforced domain |
| Times of day | `CHAR(5)` `'HH24:MI'` + regex CHECK | fixed width, so string comparison = time comparison |
| National ID | `CHAR(14)` + regex `^[0-9]{14}$` | Egyptian 14-digit format; never used in arithmetic |

## 6. Indexes

Oracle automatically indexes every PK and UNIQUE constraint. We add 10 more indexes, only where an FK or a frequent search is not already the leading column of an existing index. Reasons:

- They speed up joins and filters.
- They avoid locking the whole child table when a parent key is deleted or updated.

| Index | Used by |
|---|---|
| `ix_enrollments_offering (offering_id, status)` | capacity counting on every registration (hot path) |
| `ix_schedules_room_day (classroom_id, day_of_week)` | room clash detection |
| `ix_attendance_enrollment` | absence % per student/course |
| `ix_offerings_semester`, `ix_offerings_instructor` | "what is offered this term", teaching load, instructor clash |
| `ix_fees_semester`, `ix_payments_fee` | fee reports, payments of an invoice |
| `ix_students_department`, `ix_instructors_department`, `ix_courses_department` | per-department lists |

Deliberately **not** indexed: low-selectivity columns such as `status` and `gender` on their own, and FKs already covered by a composite UNIQUE index (listed in `02_constraints_indexes.sql`).

## 7. Normalization (3NF)

- **1NF:** every column holds a single atomic value, and there are no repeating groups. For example, a schedule slot is one row; it is not a list of days in one column.
- **2NF:** every non-key column depends on the whole key. Associative tables with composite natural keys (`ENROLLMENTS`, `ATTENDANCE`, `STUDENT_FEES`) store only facts about the *combination*.
- **3NF:** no non-key column depends on another non-key column:
  - **Schedules:** the instructor is *not* repeated in `SCHEDULES`; it comes from `COURSE_OFFERINGS`.
  - **Faculty:** a student's faculty is *not* stored in `STUDENTS`; it comes through `DEPARTMENTS`.
  - **Derived values:** `total_mark`, `total_amount` and `balance` are **virtual columns**. They are computed and never stored, so they can't go out of date.
- **Controlled denormalization:** `student_fees.amount_paid` and `status` duplicate information that could be derived from `PAYMENTS`. They are kept for fast invoice queries and kept **always consistent** by triggers plus the CHECK `ck_fees_status_consistent`. Validation test G03 checks that `amount_paid = Σ payments` for every invoice.

## 8. PL/SQL objects (all used; mapped to demos)

| Object | Type | Used for / demo |
|---|---|---|
| `fn_letter_grade`, `fn_grade_points` | function | grade scale (trigger, views) — demo 7, 10 |
| `fn_student_gpa` | function | weighted GPA — demo 7, 10 |
| `fn_absence_pct` | function | exam-bar rule, attendance views — demo 6, 11, 14 |
| `fn_fee_balance` | function | balance lookup — demo 10 |
| `sp_register_student` | procedure | register student, generate code — demo 9, transactions |
| `sp_generate_semester_fees` | procedure | issue invoices (set-based) — transactions demo |
| `sp_print_transcript` | procedure, 2 explicit cursors (one parameterised) | transcript — demo 7, 11 |
| `sp_report_exam_bar` | procedure, explicit parameterised cursor | barred students — demo 11 |
| `sp_close_full_offerings` | procedure, cursor `FOR UPDATE` + `WHERE CURRENT OF` | close full offerings — test H01 |
| `ums_errors` | package (spec only) | named exceptions — demo 14 |
| `pkg_enrollment` | package (overloaded `enroll_student`, `drop_enrollment`, `seats_left`) | demos 3–5, concurrency |
| `pkg_academic` | package (attendance, grades, publish, GPA) | demos 6–7, 14 |
| `pkg_finance` | package (payments, status; private helper) | demos 8, 13, 14, transactions |
| 9 triggers | row/statement, BEFORE/AFTER | listed in §4 — demo 12 |
| 7 views | reporting | demos 1–8 |
