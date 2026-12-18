# University Management System — Group 22

An Oracle database project covering students, faculties, departments, staff, courses, registration, schedules and classrooms, attendance, grades and results, and tuition fees and payments.

It is a **database-only** deliverable: SQL and PL/SQL, demos, tests, backup/recovery evidence and documentation.

- **Database:** Oracle AI Database 26ai Free (23.26), running natively (ARM64) in Docker on Apple Silicon.
- **Schema:** `UMS` in the pluggable database `FREEPDB1`.
- **Size:** 16 tables, 5 functions, 5 procedures, 4 packages, 9 triggers, 7 views.

## Quick start
```bash
cp .env.example .env            # then put strong passwords in .env (never commit it)
./scripts/setup_oracle.sh       # creates container ums-g22-oracle + volume ums-g22-oradata (measured: healthy after ~40 s)
./scripts/run_all.sh            # creates user UMS, all objects and seed data  -> evidence/01_run_all.log
./scripts/run_tests.sh          # validation tests + transaction demo         -> evidence/03, 04
./scripts/sql.sh                # interactive SQL*Plus session as UMS
```
Stop or start the database with `docker stop ums-g22-oracle` and `docker start ums-g22-oracle`. Data persists in the named volume.

## Demos
- **All 19 mandatory scenarios:** [docs/demo-guide.md](docs/demo-guide.md).
- **Demo records:** [docs/demo-data-cheatsheet.md](docs/demo-data-cheatsheet.md) (which student is full, barred, unpaid, …).

| Topic | Command |
|---|---|
| Scenarios 1–14 | `./scripts/sql.sh sql/16_live_demo.sql` (rolls back at the end) |
| Transactions | `./scripts/sql.sh sql/10_transactions_demo.sql` |
| Concurrency (2 terminals) | `./scripts/concurrency_session.sh A` and `./scripts/concurrency_session.sh B`, or `./scripts/test_concurrency_auto.sh` |
| Backup / recovery | `./scripts/test_recovery_datapump.sh`; `./scripts/rman_enable_archivelog.sh` (once), then `./scripts/test_recovery_rman.sh` |
| Regenerate ERD | `./scripts/generate_erd.sh` (reads the live data dictionary → `docs/ERD.drawio` + `docs/ERD.png`) |

## Repository layout
```
docs/       requirements (traceability matrix), design, ERD, test plan, concurrency, backup, demo guide, viva notes (EN + AR)
sql/        numbered scripts, run in order by sql/run_all.sql
scripts/    bash wrappers (read .env, run SQL*Plus inside the container, write evidence logs)
tools/      seed-data generator (Python) and ERD generator
evidence/   real logs produced by the scripts
backups/    Data Pump / RMAN output (git-ignored, bind-mounted into the container)
```

### SQL script order
| File | Contents |
|---|---|
| `00_create_user.sql` | Tablespace, user `UMS`, grants, Data Pump directory (run as SYSDBA) |
| `01_create_tables.sql` | 16 tables, identity PKs, virtual columns |
| `02_constraints_indexes.sql` | FK / UNIQUE / CHECK constraints, 10 justified indexes |
| `03_functions.sql` | Letter grade, grade points, GPA, absence %, fee balance |
| `04_triggers.sql` | Grade calculation + audit, fee status, payment sync, capacity, timetable clashes, session and attendance validation |
| `05_procedures.sql` | Student registration, semester fee generation |
| `06_cursors.sql` | Transcript (nested explicit cursors), exam-bar report, close full offerings (`FOR UPDATE` / `WHERE CURRENT OF`) |
| `07_packages.sql` | `ums_errors`, `pkg_enrollment`, `pkg_academic`, `pkg_finance` |
| `08_views.sql` | Reporting views |
| `09_seed_data.sql` | Generated realistic Egyptian sample data (amounts in EGP) |
| `10`–`16` | Transactions demo, concurrency sessions A/B, validation tests, backup fingerprint, row counts, live demo |

**Note on numbering.** The brief's example order is seed → views → procedures → functions → cursors → triggers. Here, functions and triggers are created *before* the seed data, so every seed row passes through the same business rules (grade calculation, fee status, capacity, clash checks) as live data. Views come after packages because they use the functions.

## Credentials and safety
- Passwords live only in `.env`, which is git-ignored. `.env.example` contains placeholders.
- Scripts pass passwords to SQL*Plus through stdin, so they never appear in `ps` output or in logs.
- Project work uses the application user `UMS`. SYSDBA (OS authentication inside the container) is used only to create the user and for ARCHIVELOG/RMAN.
- Every Docker resource is prefixed with `ums-g22-`. No other container, volume or image is touched.
- Oracle listens on `127.0.0.1:1521` only.

## Documentation
| Document | Purpose |
|---|---|
| [requirements.md](docs/requirements.md) | Requirement → implementation → test → status matrix |
| [database-design.md](docs/database-design.md) | Entities, relationships, keys, business rules, error codes |
| [design-decisions.md](docs/design-decisions.md) | Why things are done this way |
| [ERD.png](docs/ERD.png) / [ERD.drawio](docs/ERD.drawio) | Diagram generated from the live schema |
| [test-plan.md](docs/test-plan.md) | Test cases and actual results |
| [concurrency-demo.md](docs/concurrency-demo.md) | Two-session locking demo |
| [backup-recovery.md](docs/backup-recovery.md) | Data Pump + RMAN procedures and results |
| [viva-qa.md](docs/viva-qa.md), [viva-notes-ar.md](docs/viva-notes-ar.md) | Viva preparation (English / Arabic) |
