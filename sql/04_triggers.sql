--------------------------------------------------------------------------------
-- 04_triggers.sql
-- RUN AS : UMS (FREEPDB1)
--
-- Design rule used in this project:
--   * TRIGGERS + CONSTRAINTS protect INVARIANTS that must hold no matter how
--     data arrives (seed script, package call, or a raw INSERT in a SQL tool).
--   * PACKAGES implement WORKFLOW rules (e.g. "registration only for ACTIVE
--     students in OPEN offerings") and give friendly, specific errors.
--
-- Trigger                       Timing / level              Purpose
-- trg_grades_bi_letter          BEFORE INSERT/UPDATE, row   letter grade + points
-- trg_grades_audit              AFTER UPDATE/DELETE, row    audit trail of mark changes
-- trg_fees_bi_status            BEFORE INSERT/UPDATE, row   UNPAID/PARTIAL/PAID status
-- trg_payments_sync_fee         AFTER INS/UPD/DEL, row      keep amount_paid in sync, block overpayment
-- trg_enrollments_capacity      AFTER INSERT/UPDATE, stmt   offering never exceeds capacity
-- trg_offerings_capacity_guard  BEFORE UPDATE, row          capacity cannot drop below enrolled
-- trg_schedules_clash           AFTER INSERT/UPDATE, stmt   no room/instructor double booking
-- trg_sessions_bi_validate      BEFORE INSERT/UPDATE, row   session date matches weekday & term
-- trg_attendance_bi_validate    BEFORE INSERT/UPDATE, row   attendance belongs to the right class
--
-- Why some triggers are STATEMENT-level: a row-level trigger may not query the
-- table it is defined on (ORA-04091 "mutating table"). Checks that need to
-- look at other rows of the same table (capacity, clashes) therefore run once
-- AFTER the statement, when the table is stable.
--
-- Error numbers (-200xx) are listed in docs/database-design.md and mapped to
-- named exceptions in package UMS_ERRORS (07_packages.sql).
--------------------------------------------------------------------------------
SET ECHO OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE

------------------------------------------------------------------ GRADES
CREATE OR REPLACE TRIGGER trg_grades_bi_letter
  BEFORE INSERT OR UPDATE OF coursework_mark, midterm_mark, final_mark ON grades
  FOR EACH ROW
DECLARE
  v_total NUMBER;
BEGIN
  -- The virtual column total_mark is not yet computed in a BEFORE trigger,
  -- so compute the same expression here (NULL if any component is missing).
  v_total := :NEW.coursework_mark + :NEW.midterm_mark + :NEW.final_mark;
  :NEW.letter_grade := fn_letter_grade(v_total);
  :NEW.grade_points := fn_grade_points(:NEW.letter_grade);
END;
/

CREATE OR REPLACE TRIGGER trg_grades_audit
  AFTER UPDATE OF coursework_mark, midterm_mark, final_mark OR DELETE ON grades
  FOR EACH ROW
DECLARE
  -- DELETING is a PL/SQL predicate: it cannot appear inside the SQL statement,
  -- so the values are decided here first.
  v_action     grade_audit.action%TYPE     := 'UPDATE';
  v_new_total  grade_audit.new_total%TYPE;
  v_new_letter grade_audit.new_letter%TYPE;
BEGIN
  IF DELETING THEN
    v_action := 'DELETE';
  ELSE
    v_new_total  := :NEW.coursework_mark + :NEW.midterm_mark + :NEW.final_mark;
    v_new_letter := :NEW.letter_grade;
  END IF;

  INSERT INTO grade_audit (grade_id, enrollment_id, action,
                           old_total, new_total, old_letter, new_letter)
  VALUES (:OLD.grade_id, :OLD.enrollment_id, v_action,
          :OLD.coursework_mark + :OLD.midterm_mark + :OLD.final_mark,
          v_new_total, :OLD.letter_grade, v_new_letter);
END;
/

------------------------------------------------------------------ STUDENT_FEES
CREATE OR REPLACE TRIGGER trg_fees_bi_status
  BEFORE INSERT OR UPDATE ON student_fees
  FOR EACH ROW
DECLARE
  v_total NUMBER := :NEW.tuition_amount + :NEW.services_amount - :NEW.discount_amount;
BEGIN
  :NEW.status := CASE
                   WHEN :NEW.amount_paid >= v_total THEN 'PAID'      -- includes 100% scholarship
                   WHEN :NEW.amount_paid > 0        THEN 'PARTIAL'
                   ELSE 'UNPAID'
                 END;
END;
/

------------------------------------------------------------------ PAYMENTS
CREATE OR REPLACE TRIGGER trg_payments_sync_fee
  AFTER INSERT OR UPDATE OF amount, fee_id OR DELETE ON payments
  FOR EACH ROW
DECLARE
  v_outstanding student_fees.balance%TYPE;
BEGIN
  IF INSERTING OR UPDATING THEN
    -- Lock the invoice row (FOR UPDATE) so two cashiers recording payments for
    -- the same invoice at the same time are serialized -> no lost update.
    SELECT balance INTO v_outstanding
      FROM student_fees
     WHERE fee_id = :NEW.fee_id
       FOR UPDATE;

    -- On UPDATE of the same invoice the old amount is being replaced
    IF UPDATING AND :OLD.fee_id = :NEW.fee_id THEN
      v_outstanding := v_outstanding + :OLD.amount;
    END IF;

    IF :NEW.amount > v_outstanding THEN
      RAISE_APPLICATION_ERROR(-20014,
        'Payment of ' || TO_CHAR(:NEW.amount, 'FM999G999G990D00') ||
        ' EGP exceeds outstanding balance of ' ||
        TO_CHAR(v_outstanding, 'FM999G999G990D00') || ' EGP');
    END IF;
  END IF;

  -- Remove the old amount from the old invoice ...
  IF UPDATING OR DELETING THEN
    UPDATE student_fees SET amount_paid = amount_paid - :OLD.amount
     WHERE fee_id = :OLD.fee_id;
  END IF;
  -- ... and add the new amount to the new invoice.
  -- (trg_fees_bi_status then recalculates the status automatically)
  IF INSERTING OR UPDATING THEN
    UPDATE student_fees SET amount_paid = amount_paid + :NEW.amount
     WHERE fee_id = :NEW.fee_id;
  END IF;
END;
/

------------------------------------------------------------------ ENROLLMENTS
-- Statement-level safety net: after any INSERT/UPDATE on ENROLLMENTS no offering
-- may have more active (non-DROPPED) enrollments than its capacity.
-- NOTE (concurrency): this check only sees COMMITTED rows of other sessions.
-- Two sessions inserting the last seat simultaneously could both pass it.
-- pkg_enrollment.enroll_student prevents that by locking the offering row
-- (SELECT ... FOR UPDATE) — demonstrated in 11/12_concurrency_session_*.sql.
CREATE OR REPLACE TRIGGER trg_enrollments_capacity
  AFTER INSERT OR UPDATE OF status, offering_id ON enrollments
DECLARE
  v_offering course_offerings.offering_id%TYPE;
  v_active   NUMBER;
  v_capacity NUMBER;
BEGIN
  SELECT o.offering_id, COUNT(*), o.capacity
    INTO v_offering, v_active, v_capacity
    FROM course_offerings o
    JOIN enrollments e ON e.offering_id = o.offering_id AND e.status <> 'DROPPED'
   GROUP BY o.offering_id, o.capacity
  HAVING COUNT(*) > o.capacity
   FETCH FIRST 1 ROW ONLY;

  RAISE_APPLICATION_ERROR(-20004,
    'Offering ' || v_offering || ' is full: ' || v_active ||
    ' active enrollments exceed capacity ' || v_capacity);
EXCEPTION
  WHEN NO_DATA_FOUND THEN
    NULL;                               -- no offering over capacity -> OK
END;
/

------------------------------------------------------------------ COURSE_OFFERINGS
CREATE OR REPLACE TRIGGER trg_offerings_capacity_guard
  BEFORE UPDATE OF capacity ON course_offerings
  FOR EACH ROW
DECLARE
  v_active NUMBER;
BEGIN
  SELECT COUNT(*) INTO v_active
    FROM enrollments
   WHERE offering_id = :NEW.offering_id AND status <> 'DROPPED';

  IF :NEW.capacity < v_active THEN
    RAISE_APPLICATION_ERROR(-20004,
      'Cannot reduce capacity to ' || :NEW.capacity || ': ' ||
      v_active || ' students are already enrolled');
  END IF;
END;
/

------------------------------------------------------------------ SCHEDULES
CREATE OR REPLACE TRIGGER trg_schedules_clash
  AFTER INSERT OR UPDATE ON schedules
DECLARE
  v_msg VARCHAR2(400);
BEGIN
  -- 1) Room double booking: same room, same semester, same day, overlapping time.
  --    Two intervals overlap when  startA < endB  AND  startB < endA.
  BEGIN
    SELECT 'Room ' || r.room_code || ' is double-booked on ' || a.day_of_week ||
           ' (' || a.start_time || '-' || a.end_time || ' vs ' ||
           b.start_time || '-' || b.end_time || ')'
      INTO v_msg
      FROM schedules a
      JOIN schedules b         ON b.classroom_id = a.classroom_id
                              AND b.day_of_week  = a.day_of_week
                              AND b.schedule_id  > a.schedule_id
                              AND a.start_time   < b.end_time
                              AND b.start_time   < a.end_time
      JOIN course_offerings oa ON oa.offering_id = a.offering_id
      JOIN course_offerings ob ON ob.offering_id = b.offering_id
                              AND ob.semester_id = oa.semester_id
      JOIN classrooms r        ON r.classroom_id = a.classroom_id
     FETCH FIRST 1 ROW ONLY;
    RAISE_APPLICATION_ERROR(-20007, v_msg);
  EXCEPTION
    WHEN NO_DATA_FOUND THEN NULL;
  END;

  -- 2) Instructor double booking: the instructors come from the offerings.
  BEGIN
    SELECT 'Instructor ' || i.staff_code || ' (' || i.first_name || ' ' || i.last_name ||
           ') is double-booked on ' || a.day_of_week || ' (' || a.start_time || '-' ||
           a.end_time || ' vs ' || b.start_time || '-' || b.end_time || ')'
      INTO v_msg
      FROM schedules a
      JOIN schedules b         ON b.day_of_week  = a.day_of_week
                              AND b.schedule_id  > a.schedule_id
                              AND a.start_time   < b.end_time
                              AND b.start_time   < a.end_time
      JOIN course_offerings oa ON oa.offering_id = a.offering_id
      JOIN course_offerings ob ON ob.offering_id = b.offering_id
                              AND ob.semester_id   = oa.semester_id
                              AND ob.instructor_id = oa.instructor_id
      JOIN instructors i       ON i.instructor_id  = oa.instructor_id
     FETCH FIRST 1 ROW ONLY;
    RAISE_APPLICATION_ERROR(-20008, v_msg);
  EXCEPTION
    WHEN NO_DATA_FOUND THEN NULL;
  END;

  -- 3) The room must be large enough for the offering's capacity.
  BEGIN
    SELECT 'Room ' || r.room_code || ' (capacity ' || r.capacity ||
           ') is too small for offering ' || o.offering_id || ' (capacity ' || o.capacity || ')'
      INTO v_msg
      FROM schedules s
      JOIN classrooms r       ON r.classroom_id = s.classroom_id
      JOIN course_offerings o ON o.offering_id  = s.offering_id
     WHERE r.capacity < o.capacity
     FETCH FIRST 1 ROW ONLY;
    RAISE_APPLICATION_ERROR(-20009, v_msg);
  EXCEPTION
    WHEN NO_DATA_FOUND THEN NULL;
  END;
END;
/

------------------------------------------------------------------ CLASS_SESSIONS
CREATE OR REPLACE TRIGGER trg_sessions_bi_validate
  BEFORE INSERT OR UPDATE OF session_date, schedule_id ON class_sessions
  FOR EACH ROW
DECLARE
  v_day        schedules.day_of_week%TYPE;
  v_start_date semesters.start_date%TYPE;
  v_end_date   semesters.end_date%TYPE;
BEGIN
  SELECT s.day_of_week, t.start_date, t.end_date
    INTO v_day, v_start_date, v_end_date
    FROM schedules s
    JOIN course_offerings o ON o.offering_id = s.offering_id
    JOIN semesters t        ON t.semester_id = o.semester_id
   WHERE s.schedule_id = :NEW.schedule_id;

  -- NLS_DATE_LANGUAGE is fixed so the check works in any client language
  IF TO_CHAR(:NEW.session_date, 'DY', 'NLS_DATE_LANGUAGE=ENGLISH') <> v_day THEN
    RAISE_APPLICATION_ERROR(-20011,
      'Session date ' || TO_CHAR(:NEW.session_date, 'YYYY-MM-DD') ||
      ' is not a ' || v_day || ' (the scheduled weekday)');
  END IF;
  IF :NEW.session_date NOT BETWEEN v_start_date AND v_end_date THEN
    RAISE_APPLICATION_ERROR(-20011,
      'Session date ' || TO_CHAR(:NEW.session_date, 'YYYY-MM-DD') ||
      ' is outside the semester dates');
  END IF;
END;
/

------------------------------------------------------------------ ATTENDANCE
CREATE OR REPLACE TRIGGER trg_attendance_bi_validate
  BEFORE INSERT OR UPDATE OF session_id, enrollment_id ON attendance
  FOR EACH ROW
DECLARE
  v_session_offering course_offerings.offering_id%TYPE;
  v_session_status   class_sessions.status%TYPE;
  v_enr_offering     course_offerings.offering_id%TYPE;
  v_enr_status       enrollments.status%TYPE;
BEGIN
  SELECT s.offering_id, cs.status
    INTO v_session_offering, v_session_status
    FROM class_sessions cs
    JOIN schedules s ON s.schedule_id = cs.schedule_id
   WHERE cs.session_id = :NEW.session_id;

  SELECT offering_id, status
    INTO v_enr_offering, v_enr_status
    FROM enrollments
   WHERE enrollment_id = :NEW.enrollment_id;

  IF v_enr_offering <> v_session_offering THEN
    RAISE_APPLICATION_ERROR(-20010,
      'Enrollment ' || :NEW.enrollment_id || ' does not belong to the course of session ' ||
      :NEW.session_id);
  ELSIF v_enr_status = 'DROPPED' THEN
    RAISE_APPLICATION_ERROR(-20010,
      'Enrollment ' || :NEW.enrollment_id || ' was dropped; attendance cannot be recorded');
  ELSIF v_session_status = 'CANCELLED' THEN
    RAISE_APPLICATION_ERROR(-20011, 'Session ' || :NEW.session_id || ' was cancelled');
  END IF;
END;
/

PROMPT Triggers created.
