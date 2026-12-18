# University Management System — Project Brief & Claude Instructions

> **Purpose:** This is the single source of truth for planning, implementing, testing, and documenting the DBMS practical project. Read this file completely before making changes.

## 1. Project context

- **Project number:** Group 22
- **Project title:** University Management System
- **Project type:** Database project only.
- **Frontend / Backend:** Not required. Do not build a web application, API, React app, or Node.js backend.
- **Team execution:** One student will implement and understand the whole project independently.
- **Starting point:** The project folder is initially empty.
- **Instructor clarification:** The instructor confirmed that the project must cover every item in the supplied project requirements. Missing a listed item may result in losing marks. The instructor also requested realistic-looking data in the database so the project can be demonstrated live. Aim for approximately 30–40 rows in each major/transactional table where that makes sense; small reference tables should contain a realistic number rather than artificial filler.
- **Assigned project scope:** The official Group 22 project is **University Management System**.

## 2. Official project-specific functions

The database must support all of these functions:

1. Manage student, faculty, and department data.
2. Manage teaching staff and courses.
3. Register/enroll students in courses.
4. Manage class schedules and classrooms.
5. Record student attendance and absence.
6. Record student grades and publish results.
7. Manage tuition fees and payments.

Design the schema and demonstrate these workflows. Do not silently omit a function.

## 3. General technical requirements — all are mandatory

The supplied assignment sheet lists these six areas:

### A. Database Design & ERD
- Identify entities and attributes.
- Define relationships and cardinalities.
- Define primary keys and foreign keys.
- Produce an ERD that matches the implemented schema exactly.

### B. SQL Implementation & Constraints
- Create tables with suitable data types.
- Implement SQL operations and relationships.
- Use appropriate constraints, including:
  - `PRIMARY KEY`
  - `FOREIGN KEY`
  - `NOT NULL`
  - `UNIQUE`
  - `CHECK`
- Add indexes where justified, not indiscriminately.

### C. PL/SQL Programming
Demonstrate working examples of:
- Procedures
- Functions
- Cursors
- Triggers
- Packages
- Exception handling
- Clear code structure and organization

### D. Transaction Management
Demonstrate and explain:
- `COMMIT`
- `ROLLBACK`
- `SAVEPOINT`
- Data consistency

### E. Concurrency Control
- Identify a realistic concurrent-access problem.
- Apply an appropriate Oracle/database control technique.
- Demonstrate the result using two independent database sessions/connections.
- Explain why the solution prevents an inconsistent result.

### F. Backup and Recovery
- Perform a real backup using a method supported by the chosen Oracle edition and environment.
- Perform a recovery/restore test, not just a theoretical description.
- Document commands, prerequisites, limitations, and evidence.
- Do not claim a successful recovery unless it was actually tested.

## 4. Proposed database scope

Treat this as a starting proposal, not a fixed schema. Analyze normalization, relationships, constraints, and business rules before finalizing the design.

Potential entities/tables:

- `FACULTIES`
- `DEPARTMENTS`
- `STUDENTS`
- `INSTRUCTORS`
- `COURSES`
- `SEMESTERS`
- `CLASSROOMS`
- `COURSE_ENROLLMENTS`
- `SCHEDULES`
- `ATTENDANCE`
- `GRADES`
- `STUDENT_FEES`
- `PAYMENTS`

Add, remove, or split tables only when the data model requires it. Explain each design decision. Avoid unnecessary complexity.

Important modeling considerations:
- A faculty has departments; departments belong to a faculty.
- Students belong to an appropriate department/program.
- Instructors belong to departments.
- Courses are owned/offered by departments and may be assigned to instructors through an appropriate model.
- Students and courses have a many-to-many relationship resolved through enrollment/registration.
- Course offerings should be associated with a semester/academic term. Do not confuse a reusable course catalogue entry with a course offered in a specific semester if the design needs both concepts.
- Schedules should link the relevant course offering, instructor, and classroom, and should prevent conflicting room/instructor/time assignments where practical.
- Attendance should relate to a student’s valid enrollment and a scheduled class/session or a clearly defined course offering/date.
- Grades should relate to a valid enrollment and enforce sensible grade ranges.
- Fees and payments should support full, partial, and unpaid balances, with amounts and statuses kept consistent.
- Define rules for duplicate enrollment, capacity limits, schedule clashes, attendance duplicates, grade entry, payment amounts, and invalid references.
- Use appropriate date, numeric, and monetary precision types. Store currency consistently (EGP for the demo dataset).

## 5. Realistic sample data requirements

Create a coherent, relationally consistent synthetic dataset. Use fictional people and records; do not use real students’ personal data.

Target approximately 30–40 rows in each major table when appropriate, especially:
- `STUDENTS`: at least 30
- `INSTRUCTORS`: around 30 where feasible
- `COURSES`: around 30 where feasible
- `COURSE_ENROLLMENTS`: at least 30, preferably substantially more to support meaningful queries
- `SCHEDULES`: enough rows to demonstrate different days, times, rooms, courses, and instructors
- `ATTENDANCE`: enough rows to show present, absent, and late cases across multiple students and sessions
- `GRADES`: enough rows to show different outcomes
- `STUDENT_FEES` and `PAYMENTS`: enough rows to show fully paid, partially paid, and unpaid cases

Small reference tables (for example faculties, departments, semesters, and classrooms) should have sensible counts. Do not create 30 meaningless faculties or semesters just to satisfy a row target.

Dataset quality:
- Use plausible Egyptian university-style names, student codes, department names, course titles, and EGP amounts.
- Make all foreign keys valid.
- Ensure every demonstrated scenario has data that supports it.
- Include edge cases: a student with no payment, partial payment, full payment, absent attendance, different grades, a full course offering, etc.
- Seed data must be deterministic and repeatable.
- Provide queries that show row counts and useful sample records for each table.
- Clearly state actual row counts; never claim a target was met unless verified.

## 6. Environment and tool constraints

The developer machine is a **Mac with Apple Silicon M4** (`arm64`). Docker CLI and Docker Engine are already installed and running. `docker info` reported:
- Docker Engine client 28.3.3; server 28.4.0
- Docker server architecture `aarch64`
- Docker currently has approximately 3.828 GiB memory allocated.
- There are already other containers on this machine. Do not stop, delete, prune, or modify unrelated containers, images, volumes, networks, or projects.

The user does not currently have Oracle installed. The project folder is open in VS Code.

### Database platform assumption
The assignment explicitly requires PL/SQL, so Oracle Database is the intended implementation target unless the instructor/course environment specifies otherwise. Confirm this assumption before committing to an image/version.

### Critical compatibility checks before installation
- Verify the current official Oracle Database Free container image and whether it supports Linux ARM64/aarch64 on Apple Silicon.
- Do not assume an x86_64 image will run natively.
- Prefer a supported ARM64 image. If a suitable supported image is unavailable, explain the alternatives and ask before using emulation or a different setup.
- Check available Mac RAM and free disk space before pulling/running a database image. Docker currently has only about 3.8 GiB allocated; assess whether this is sufficient and recommend a safe adjustment only if needed.
- Use official Oracle documentation/image instructions. Do not invent image tags, environment variables, ports, or startup commands.
- Do not expose database passwords in committed files. Use a local `.env` file excluded by `.gitignore`, or another safe local secret mechanism. Provide `.env.example` with placeholders only.
- Do not use `SYS` or `SYSTEM` for ordinary project work. Create a dedicated project schema/user with only the permissions needed.
- Do not overwrite or delete existing Docker resources. Use a uniquely named project container and volume, for example names prefixed with `ums-g22-`, after checking for conflicts.
- Document the exact database version, image, architecture, connection details (without passwords), and setup steps.

### VS Code
Use VS Code as the primary SQL editor if the Oracle SQL Developer extension is available and compatible. Verify the exact extension name/publisher and installation instructions. If the extension cannot connect or run a required feature, use an official Oracle client/tool as a fallback and explain why. Do not assume the extension alone provides a database server.

## 7. Required repository structure

Create a clear, beginner-friendly structure similar to:

```text
University-Management-System/
├── README.md
├── .gitignore
├── .env.example
├── docs/
│   ├── requirements.md
│   ├── design-decisions.md
│   ├── database-design.md
│   ├── ERD.drawio
│   ├── ERD.png
│   ├── test-plan.md
│   ├── concurrency-demo.md
│   └── backup-recovery.md
├── sql/
│   ├── 00_create_user_or_schema.sql
│   ├── 01_create_tables.sql
│   ├── 02_constraints_indexes.sql
│   ├── 03_seed_data.sql
│   ├── 04_views.sql
│   ├── 05_procedures.sql
│   ├── 06_functions.sql
│   ├── 07_cursors.sql
│   ├── 08_triggers.sql
│   ├── 09_packages.sql
│   ├── 10_transactions_demo.sql
│   ├── 11_concurrency_session_a.sql
│   ├── 12_concurrency_session_b.sql
│   ├── 13_validation_tests.sql
│   ├── 14_backup_recovery_notes.sql
│   └── run_all.sql
└── evidence/
    └── README.md
```

Adjust filenames and structure if the chosen Oracle tooling requires it, but keep the project easy to run and understand. Do not commit generated database files, passwords, or large backups unless explicitly requested.

## 8. Implementation and quality rules

- Use Oracle-compatible SQL and PL/SQL for the selected database version.
- Keep scripts ordered and repeatable where reasonably possible. Explain any script that is intentionally not safe to rerun.
- Use explicit column lists in `INSERT` statements.
- Use sequences/identity columns consistently and explain the choice.
- Avoid relying on implicit date or number formats; use explicit conversions or date literals.
- Use clear, consistent naming.
- Add comments explaining non-obvious logic.
- Do not create decorative PL/SQL objects that are never used.
- Each required feature must have a practical, demonstrable use case.
- Ensure packages compile; ensure procedures/functions/triggers compile and execute.
- Include positive and negative tests, including exception cases.
- Validate referential integrity and business rules.
- Ensure the ERD is generated from or reconciled against the final implemented schema. It must show PKs, FKs, relationship names/cardinalities, and all implemented tables.
- Include a single documented execution order and a convenient master script where feasible.
- If SQL Developer extension or command-line execution has limitations with multi-statement scripts, document how to run each script correctly.
- Never fabricate test output, screenshots, backup success, or recovery success.

## 9. Mandatory test and demonstration scenarios

Prepare a concise live-demo script that can be followed during the practical assessment. Include commands and expected outcomes for at least:

1. Display all tables and row counts.
2. Show the ERD and explain key relationships.
3. Insert or register a student in a course successfully.
4. Attempt duplicate enrollment and show the expected rejection.
5. Demonstrate course capacity validation.
6. Record attendance and reject a duplicate attendance record for the same student/session.
7. Enter grades and calculate/display a student result or GPA using the implemented rules.
8. Show a fully paid student, a partially paid student, and an unpaid student.
9. Demonstrate a procedure.
10. Demonstrate a function.
11. Demonstrate an explicit cursor.
12. Demonstrate a trigger firing.
13. Demonstrate a package procedure/function.
14. Demonstrate exception handling for an invalid operation.
15. Demonstrate `SAVEPOINT`, make a change, `ROLLBACK TO SAVEPOINT`, and explain the result.
16. Demonstrate `COMMIT` and verify the persisted change.
17. Demonstrate a full `ROLLBACK` and verify the change was not persisted.
18. Run the two-session concurrency scenario and explain the locking/consistency behavior.
19. Perform backup and a real restore/recovery verification using the supported method.

For concurrency, write two clearly separated session scripts and exact run instructions. Use a realistic invariant such as not exceeding course capacity or preventing two schedules from occupying the same room at the same time. Explain the isolation/locking strategy and demonstrate the race condition or blocking/rejection behavior as appropriate.

For backup/recovery, distinguish logical export/import from physical backup/recovery. Choose a method actually supported by the selected Oracle edition and container setup. If full physical recovery is not supported or cannot be safely demonstrated in the available environment, state the limitation and provide the strongest valid tested alternative; do not misrepresent it.

## 10. Execution workflow — work in phases

Do not attempt to generate the entire project in one unreviewed burst. Work through these phases, verifying each before moving on:

### Phase 0 — Inspect and prepare environment
1. Inspect the current folder and existing files.
2. Inspect Docker state and available memory/disk without changing unrelated resources.
3. Verify Oracle Free image/version and ARM64 compatibility using official sources.
4. Ask the user before any potentially destructive operation, before changing Docker resource allocation, and before choosing emulation or a non-Oracle alternative.
5. Prepare a safe local environment and connection instructions.
6. Confirm a successful Oracle connection and run a harmless version query.

### Phase 1 — Requirements and design
1. Convert this brief into a traceable requirements checklist.
2. Design a normalized schema and explain the entities, keys, relationships, cardinalities, and constraints.
3. Review business rules and edge cases.
4. Produce an initial ERD.
5. Stop and summarize design decisions and unresolved questions for user approval before implementing the full schema.

### Phase 2 — Schema and sample data
1. Create tables, keys, constraints, and justified indexes.
2. Insert coherent synthetic data.
3. Verify row counts and relationships.
4. Provide useful validation queries.
5. Do not proceed with invalid or inconsistent seed data.

### Phase 3 — PL/SQL
Implement and test procedures, functions, cursors, triggers, packages, and exception handling. Map every object to a requirement and demo scenario.

### Phase 4 — Transactions and concurrency
Implement and test COMMIT, ROLLBACK, SAVEPOINT, and a genuine two-session concurrency demonstration. Document exact steps and expected results.

### Phase 5 — Backup and recovery
Perform and verify a real supported backup/restore test. Document the method and limitations accurately.

### Phase 6 — Final ERD and documentation
Regenerate/reconcile ERD from the final schema. Finish README, design documentation, setup instructions, test plan, concurrency guide, and backup/recovery guide.

### Phase 7 — Final audit and handover
Run all scripts/tests in a clean, documented order. Produce a requirement-to-evidence matrix showing:
- Requirement
- Implemented object/script
- Test command or scenario
- Actual result
- Evidence location
- Status (`PASS`, `FAIL`, or `NOT VERIFIED`)

Do not mark a requirement complete unless it has been executed and verified.

## 11. How to communicate with the user

The user is learning the database environment and will implement/present the project independently.

- Explain important decisions in straightforward language.
- Do not assume the user already understands Oracle, SQL Developer, PL/SQL, Docker, transactions, or ERDs.
- Before a major phase, explain what you plan to do and why.
- Ask only for decisions that genuinely require the user's input.
- Do not ask the user to repeat information already in this brief.
- Never run destructive Docker commands or delete existing data/resources without explicit approval.
- Do not hide errors. Explain them and propose a safe fix.
- At each phase boundary, provide a short status report, changed files, tests actually run, results, and next step.
- Keep the user able to explain the project in the practical exam; include short explanations and likely viva questions as the project develops.

## 12. First task

Start with **Phase 0 only**:
1. Read this file completely.
2. Inspect the current workspace and environment.
3. Report Docker/architecture/memory/disk findings.
4. Verify the current official Oracle image/version and ARM64 compatibility.
5. Recommend the safest installation path for this Mac M4.
6. Do not yet generate all SQL code or implement the whole project.
7. Do not modify/delete unrelated Docker resources.
8. Ask for approval before any action that changes system settings, downloads a large image, creates persistent Docker volumes, or otherwise has meaningful side effects.

Once the environment is ready, proceed to Phase 1 and wait for design approval before full implementation.
