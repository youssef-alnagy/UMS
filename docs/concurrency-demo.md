# Concurrency Control Demo — "the last seat"

## 1. The realistic problem

`IS321 Data Warehousing` (2026-FALL) has **capacity 10** and **9 students**, so exactly **one seat** is free.
Two registrars, at two desks (two independent database sessions), each try to give that seat to a different student at the same moment:

| Session | Registrar registers |
|---|---|
| A (terminal 1) | `20230003` Seif Fahmy |
| B (terminal 2) | `20240003` Habiba Mansour |

**Invariant to protect:** the number of active enrollments in an offering must never exceed its capacity.

## 2. Why it can go wrong (race condition)

The naive logic is **check → decide → write**:

1. Read the number of free seats.
2. If it is greater than 0, INSERT the enrollment.

Oracle's default isolation level is **READ COMMITTED**. Every query sees only data that was **committed** before the query started; it never sees another session's uncommitted changes. So:

| Time | Session A | Session B |
|---|---|---|
| t1 | reads seats_left = **1** | |
| t2 | INSERT (not committed) | |
| t3 | | reads seats_left = **1** (A's row is invisible) |
| t4 | | INSERT, COMMIT |
| t5 | COMMIT | |
| result | **11 students in a 10-seat course** ❌ | |

The statement-level trigger `trg_enrollments_capacity` also passes in both sessions, because it can only see committed rows plus its own session's rows. Triggers that check other rows are **not** sufficient protection under concurrency. This is a classic exam point.

## 3. The control technique: pessimistic row locking (`SELECT … FOR UPDATE`)

`pkg_enrollment.enroll_student` locks the **offering row** *before* counting the seats:

```sql
SELECT * INTO v_offer FROM course_offerings
 WHERE offering_id = p_offering_id
   FOR UPDATE;              -- exclusive row lock until COMMIT/ROLLBACK
...
IF seats_left(p_offering_id) <= 0 THEN RAISE_APPLICATION_ERROR(-20004, '... is full');
INSERT INTO enrollments ...
```

| Time | Session A | Session B |
|---|---|---|
| t1 | locks offering row, counts 9/10, INSERT | |
| t2 | | `SELECT … FOR UPDATE` on the same row → **waits** (`enq: TX - row lock contention`) |
| t3 | COMMIT → lock released | |
| t4 | | lock acquired, re-reads the count = **10/10** → **ORA-20004 offering full** ✅ |

**Why this prevents the inconsistent result.** The lock turns the critical section (count, then insert) into a *serial* operation for that one offering. Only one session at a time can be between "count" and "commit". The waiting session always counts *after* the other one has committed.

- **Row lock, not table lock.** Registrations for other courses lock different offering rows, so they are never blocked.
- **No deadlock risk here.** Each registration locks exactly one offering row, so a cycle of waits can't form. If a deadlock did occur, Oracle would detect it and raise ORA-00060 in one session.
- **Alternatives considered:**
  - `SERIALIZABLE` isolation: one session would get ORA-08177 and the application would have to retry.
  - Optimistic locking with a version column: needs a retry loop.
  - A materialized counter with a CHECK constraint: also works, but adds denormalization.

## 4. How to run it (two terminals)

The container must be running (`docker start ums-g22-oracle`).

```bash
# Terminal 1
./scripts/concurrency_session.sh A
# Terminal 2 (start it when A stops at prompt [A1])
./scripts/concurrency_session.sh B
```

Press ENTER **only** when a `>>>` prompt tells you to. Follow the prompts in this order:

| Step | Where | What happens |
|---|---|---|
| A1 | A | A reset the demo, read 1 free seat and inserted **without** committing. Now start B. |
| B0 | B | Press ENTER. B also reads **1 free seat** (A's row is invisible), inserts and **commits**. |
| A1 | A | Press ENTER. A commits. The result shows **enrolled 11 > capacity 10: OVERBOOKED**. A repairs the data and starts PART 2: it enrolls through the package and keeps the lock. |
| B1 | B | Press ENTER. B calls the package and **hangs**. This is correct: it is waiting for A's lock. |
| A2 | A | Press ENTER. A shows, from `V$SESSION`, that B's SID is blocked by A's SID (`enq: TX - row lock contention`), then commits. |
| B | B | B resumes immediately, prints how long it waited, and is **REJECTED: ORA-20004 offering full**. |
| A3 | A | Press ENTER. Final state **10/10**. A resets the data so the demo can be repeated. |

When each script prints `DONE`, press **Ctrl+D** to close that session.

**Alternative in VS Code.** Open two SQL Developer worksheets with two **separate** connections and run the statements block by block. In SQL Developer, use a separate connection per tab ("unshared worksheet"), otherwise both tabs share one session.

**Automated verification**, which uses the same two scripts as two real connections with timed ENTER presses:

```bash
./scripts/test_concurrency_auto.sh      # evidence/05_concurrency_session_a.log / _b.log
```

## 5. Viva questions

- **Why didn't the UNIQUE constraint stop the overbooking?** It only prevents the *same* student twice. Here two *different* students were inserted.
- **Why does B wait instead of failing?** `FOR UPDATE` waits by default. `FOR UPDATE NOWAIT` would fail immediately with ORA-00054, and `WAIT 5` would wait up to 5 seconds.
- **What releases the lock?** Only COMMIT or ROLLBACK of session A. Locks are never released in the middle of a transaction.
- **Do readers block?** No. In Oracle, plain SELECTs never wait for writers; they read the committed version from undo (multi-version read consistency).

## Measured result (final clean-rebuild run, `scripts/test_concurrency_auto.sh`)
From `evidence/05_concurrency_session_a.log` and `_b.log`:
- **Part 1, no lock.** Both sessions read `seats_left = 1` and both inserted. After both committed, IS321 had **11 enrolled for capacity 10** (overbooked). The statement-level capacity trigger did not stop it, because each session's trigger only sees committed data plus its own changes. The trigger alone is therefore not enough under concurrency.
- **Part 2, `SELECT … FOR UPDATE` in `pkg_enrollment`.** From session A, `v$session` showed session B blocked by A with event `enq: TX - row lock contention`. B waited about 8 s (until A committed), re-counted, and was **rejected with ORA-20004 "Offering 25 is full (capacity 10)"**. Final state: **10/10**, consistent.
