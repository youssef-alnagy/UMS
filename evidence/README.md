# Evidence

These are raw logs produced by the scripts. They are real output and have not been edited. Each script overwrites its own log when it is run again.

| File | Produced by | Proves |
|---|---|---|
| `00_environment.log` | output of `scripts/setup_oracle.sh` (captured with `tee`) | Oracle version, architecture, container health |
| `01_run_all.log` | `scripts/run_all.sh` | Every object created and VALID; seed row counts |
| `03_validation_tests.log` | `scripts/run_tests.sh` | Every PASS/FAIL validation test (constraints, rules, PL/SQL) |
| `04_transactions_demo.log` | `scripts/run_tests.sh` | COMMIT, ROLLBACK, SAVEPOINT behaviour |
| `05_concurrency_session_a.log` / `_b.log` | `scripts/test_concurrency_auto.sh` | Lost update without a lock; blocking and rejection with `FOR UPDATE` |
| `06_datapump_recovery.log` | `scripts/test_recovery_datapump.sh` | Logical backup, disaster, restore, fingerprint diff |
| `07a_enable_archivelog.log` | `scripts/rman_enable_archivelog.sh` | ARCHIVELOG mode enabled |
| `07_rman_recovery.log` | `scripts/test_recovery_rman.sh` | Physical backup, datafile loss, restore + recover, fingerprint diff |
| `08_live_demo.log` | `scripts/sql.sh sql/16_live_demo.sql` | Demo scenarios 1–14 |

Passwords never appear in these logs: scripts send them through stdin, and `SET VERIFY OFF` stops SQL*Plus from echoing substitutions.
