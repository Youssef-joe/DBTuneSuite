# Connection Pooling with External Poolers (PostgreSQL)

This extends the Connection Pooling experiment (paper Section 20 / Appendix V, scripts in `../postgres/`).
That experiment compares no pool (SQLAlchemy `NullPool`) with a pool **inside the client process** (SQLAlchemy `QueuePool`).
Here we add **external poolers**: separate processes between the clients and PostgreSQL, shared by every client process.
Two free poolers are tested, **pgagroal** and **PgBouncer**. Each one's settings are in a single config file, and the settings users are expected to change are marked `[KNOB]`.

## 1. Experiment Goal

To measure how an external connection pooler changes response time and **how many clients get served** when the number of concurrent clients exceeds PostgreSQL's `max_connections`, and how this compares with no pool and with a client-side pool.

## 2. Experiment Setup

- **Data:** the suite's `employees` table, 10^5 rows (`data_generation/employees/`), no indexes. A 10^7-row table with the same layout is created by `init_db_10_7.sql` (database `employees7`).
- **Workload (same as Section 20):** each client opens a connection (or borrows one), runs one 5-row `INSERT INTO employees ...`, commits and disconnects. Inserted rows are deleted after each run. A point-`SELECT` workload is also provided (`WORKLOADS=select`).
- **Parameters (same as Section 20):** threads/clients = 10, 100, 500; `max_connections` = pool size = 25, 50, 100 (PostgreSQL is restarted for each value). 11 runs per setting, the first is dropped.
- **Modes:**

  | Mode | Path |
  |---|---|
  | `simple` | client → PostgreSQL, a new connection per client (suite's `simple.py`) |
  | `pool` | client with SQLAlchemy `QueuePool` → PostgreSQL (suite's `pool.py`) |
  | `pgagroal` | client → pgagroal → PostgreSQL (the installed release) |
  | `pgagroal_dev` | the same with a pgagroal development build, optional (`PGAGROAL_DEV_DIR=<install prefix>`) |
  | `pgbouncer` | client → PgBouncer → PostgreSQL |

- **Two clients:**
  - `python` (`client.py`): the suite's `simple.py` / `pool.py` in one file, with the same query, timing and retry rule (up to 2000 retries). It also records what those scripts drop: clients served, retries, and per-client latency.
  - `pgbench -C -t 1 -c N -j N`: one new connection and one transaction per client, one thread per client, all started together. We added it because Python threads start and connect one after another, so the Python client rarely has more connections open than `max_connections` at the same moment.
    The thread count matters. `pgbench` opens its clients' connections one after another inside each thread. With fewer threads than clients (`PGBENCH_JOBS=8`), a pooler that makes a client wait during connect for a free server connection (pgagroal) blocks the whole thread, and all threads can end up waiting while holding connections they cannot finish. Our first run used 8 threads and pgagroal looked hung; that was the client, not the pooler.
- **Response time** = wall time for all clients of one run to finish, like the suite. For runs where some clients were refused, it covers only the clients that were served. Read it together with the success rate.
- **Each run is limited to 60 s.** A run that hangs is recorded as a timeout. After 2 timeouts in a row, the remaining runs of that setting are skipped.
- **Only one pooler runs at a time.** An idle pooler holds server connections and would take slots away from the other modes.

## 3. How users change the pooling settings

Every setting below is in a config file that is checked in. The runner copies the file and only rewrites the pool size, so any other change you make is used as is.

**PgBouncer** (`pgbouncer/pgbouncer.ini`)

| Setting | What it does | Used here |
|---|---|---|
| `pool_mode` [KNOB] | `session` = the server connection goes back to the pool when the client disconnects. `transaction` = after each transaction (more sharing, but breaks session state such as `SET`). `statement` = after each statement. | `session` |
| `default_pool_size` [KNOB] | Server connections per database/user pair, i.e. the pool size. Keep it below PostgreSQL's `max_connections`. | 25 / 50 / 100 |
| `max_client_conn` [KNOB] | Clients PgBouncer accepts. Clients beyond the pool size wait in a queue instead of being refused. | 1000 |
| `listen_backlog` [KNOB] | Connection attempts the kernel queues for PgBouncer before it accepts them (default 128). See "Connection bursts" below. | 1024 |
| `reserve_pool_size` [KNOB] | Extra server connections allowed when clients wait longer than `reserve_pool_timeout`. | 0 |
| `server_idle_timeout` [KNOB] | Seconds before an idle server connection is closed. | 600 |
| `query_wait_timeout` | Seconds a client may wait for a server connection before it gets an error. | 30 |

**pgagroal** (`pgagroal/pgagroal.conf`)

| Setting | What it does | Used here |
|---|---|---|
| `max_connections` [KNOB] | Server connections pgagroal keeps to PostgreSQL, i.e. the pool size. Must be lower than PostgreSQL's `max_connections`. | 25 / 50 / 100 |
| `pipeline` [KNOB] | `performance` (fastest, no TLS), `session` (all features), `transaction` (connection returned after each transaction; needs a users file). | `performance` |
| `idle_timeout` [KNOB] | Seconds before an idle server connection is closed. | 600 |
| `blocking_timeout` | Seconds a client waits for a free server connection before an error. | 30 |
| `backlog` [KNOB] | Connection attempts the kernel queues for pgagroal before it accepts them (default `max(max_connections / 4, 16)`). See "Connection bursts" below. | 1024 |
| `ev_backend` [KNOB] | Event loop: `io_uring` (Linux default), `epoll`, `kqueue` (macOS). | `epoll` |

**Connection bursts: the listen queue.** When many clients connect in the same instant, the ones the server has not accepted yet wait in a kernel queue. If the queue is full, Linux drops the extra connection attempts and each client retries after 1 s, then 2 s, 4 s, and so on. With the default queue lengths this decided the result:

| Setting | 100 clients at once, pool 50 | 500 clients at once, pool 50 |
|---|---|---|
| pgagroal dev build, `backlog` default (16) | 1.3–2.1 s, 80–102 dropped attempts per run | 3.1–25 s, one run served 287 of 500 |
| pgagroal dev build, `backlog = 1024`, `ev_backend = epoll` | 0.10–0.11 s, none dropped | 500 of 500 in every run |
| pgagroal dev build, `backlog = 1024`, `ev_backend = io_uring` | not measured | pgagroal stops with `FATAL io_uring overflow`; 16–41 of 500 served |

(3 runs each, `pgbench` with a point `SELECT`; dropped attempts are the kernel's `ListenOverflows` counter.)
PgBouncer showed the same effect with `listen_backlog = 128`: about 1.3 s at 500 clients, against 0.25 s with 1024.
PostgreSQL itself uses a queue of `2 × max_connections`, which is not a setting. This is why the no-pool times with `pgbench` jump once clients exceed it (see the results).

**Experiment grid** (`run_postgres_external.sh`, each can be set from the environment):
`POOL_SIZES`, `THREADS_SET`, `MODES`, `WORKLOADS`, `CLIENTS`, `RUNS`, `RUN_TIMEOUT`, `PGBENCH_JOBS` (pgbench threads, default one per client).

## 4. How to run

Requirements: PostgreSQL (client and server), `pgagroal`, `pgbouncer`, Python 3 with `sqlalchemy psycopg2-binary numpy pandas` (and `matplotlib` for the figures). On Linux, PostgreSQL's apt repository (apt.postgresql.org) packages all of them.
Edit the connection settings at the top of `run_postgres_external.sh` (port, user, `PG_BIN`), then run:

```bash
bash run_postgres_external.sh employees                       # full grid
POOL_SIZES=25 THREADS_SET="100 500" MODES="simple pgbouncer" \
  bash run_postgres_external.sh employees                     # a smaller run
PGAGROAL_DEV_DIR=$HOME/pgagroal-master MODES=pgagroal_dev \
  bash run_postgres_external.sh employees                     # add a pgagroal development build
python analyze.py results/employees_external_pooling.csv      # tables + figures

# 10^7 rows: create database employees7, load it, then run with BASE_ROWS
createdb -p 5440 employees7 && psql -p 5440 -d employees7 -f init_db_10_7.sql
BASE_ROWS=10000000 PGAGROAL_DEV_DIR=$HOME/pgagroal-master \
  bash run_postgres_external.sh employees7
```

Results are appended to `results/<db>_external_pooling.csv`. The first five columns are the suite's own format (`execution_time, response_time, mode, pool_or_max_conn, threads`), followed by `workload, client, run, successes, retries, gave_up, lat_mean, lat_p50, lat_p95, lat_max, status`.
`results/<db>_external_env.txt` records the machine and versions, one block per invocation.
`analyze.py` writes `results.md` (tables in the paper's format), `summary.csv`, and `pooling_<workload>_pool<N>.png`.

## 5. Quantitative Results

See [`results/results.md`](results/results.md) for "average response time (standard deviation)" for every thread count and pool size, with speedup and % of clients served, and `results/pooling_insert_pool{25,50,100}.png` for the figures.

Environment for the numbers in this folder:
- Ubuntu 24.04 VM (8 vCPU, 12 GiB) on an Intel i9-9980HK Mac, with client and server in the same VM.
- PostgreSQL 16.16, pgagroal 2.1.0 and PgBouncer 1.26.1 (PGDG packages), pgagroal development build `7c271ec` (2.2.0-dev, Nov 2026), SQLAlchemy 2.1.9, Python 3.12.
- All 891 runs are from 2026-11-30 and none timed out.
- This is a first run. Absolute times are only comparable with each other, not with the paper's server.

Mean response time in seconds at 100 and 500 clients (speedup over no pool in brackets):

| Client | Pool = max conn. | Clients | No pool | Client pool | pgagroal 2.1.0 | pgagroal dev | PgBouncer |
|---|---|---|---|---|---|---|---|
| Python | 25 | 100 | 0.133 | 0.069 (1.9×) | 0.106 (1.2×) | 0.104 (1.3×) | 0.101 (1.3×) |
| Python | 25 | 500 | 0.660 | 0.340 (1.9×) | 0.604 (1.1×) | 0.514 (1.3×) | 0.494 (1.3×) |
| Python | 100 | 500 | 0.672 | 0.354 (1.9×) | 0.550 (1.2×) | 0.628 (1.1×) | 0.497 (1.4×) |
| pgbench | 25 | 100 | 1.11 | n/a | 0.116, 97.8% served | 0.076 (15×) | 0.071 (16×) |
| pgbench | 25 | 500 | 11.1, 99.1% served | n/a | 0.348, 96.3% served | 0.278 (40×) | 0.256 (44×) |
| pgbench | 50 | 100 | 0.110 | n/a | 0.075 (1.5×) | 0.075 (1.5×) | 0.070 (1.6×) |
| pgbench | 50 | 500 | 2.02 | n/a | 0.281, 96.9% served | 0.306 (6.6×) | 0.254 (8.0×) |
| pgbench | 100 | 500 | 2.02 | n/a | 0.286 (7.1×) | 0.404 (5.0×) | 0.249 (8.1×) |

## 6. Qualitative Conclusions (first run, insert workload, 10^5 rows)

1. **With the suite's Python client, the pool inside the client is the best option.** SQLAlchemy `QueuePool` is about 1.9× faster than no pool at 100–500 threads, in line with Section 20. An external pooler helps less: 1.0–1.4× for PgBouncer and both pgagroal builds. Each client still opens a new TCP connection and completes a startup handshake with the pooler. The pooler only saves the PostgreSQL backend start, which is a smaller part of the cost.
2. **When clients connect in a burst (`pgbench`), an external pooler helps far more, and most when clients exceed `max_connections`.** Without a pool, PostgreSQL still served 99–100% of clients, but they waited in the kernel's listen queue: 1.1 s for 100 clients and 11 s for 500 at `max_connections` = 25. PgBouncer and the pgagroal development build served every client and were 1.5–16× faster at 100 clients and 5–44× faster at 500. This is the case Section 20 aims at ("client threads exceed the maximum number of allowable connections"). The suite's Python client does not reach it, because its threads rarely overlap enough.
3. **The two poolers perform about the same once both are tuned.** PgBouncer was slightly faster in most `pgbench` settings (for example 0.256 s against 0.278 s at 500 clients, pool 25). The pgagroal 2.1.0 release left 2–4% of clients unserved in three burst settings; the development build served all of them.
4. **The pooler's listen queue and event loop matter as much as the pool size.** With default settings, pgagroal took 1.3–2.1 s for a burst of 100 clients (0.1 s after raising `backlog`), and its `io_uring` event loop stopped under 500 simultaneous connections. PgBouncer's default `listen_backlog` cost about 1 s at 500 clients. See "Connection bursts" in Section 3.
5. **Pool size (25 / 50 / 100) matters much less than whether there is a pool**, as Section 20 also found. The exception is no pool with `pgbench` at `max_connections` = 25, where PostgreSQL's short listen queue adds seconds of waiting.
6. **How the client opens connections changes the conclusion.** The same poolers looked very different with the Python client, with `pgbench` on 8 threads, and with `pgbench` on one thread per client. Results for pooling should state the client's concurrency model, and report clients served and retries next to the time.

**Limitations:**
- The numbers come from one VM with client and server on the same host.
- Two table sizes (10^5 and 10^7 rows) and only the insert workload have been run. The 10^7 results (2026-12-04, same VM, 891 runs, none timed out) are in `results/10_7/results.md`; the conclusions are the same as with 10^5 rows (PgBouncer up to 52× faster than no pool at 500 clients, pool 25).
- The "Connection bursts" table is from separate 3-run checks, not from the main grid.
- The pgagroal development build is one commit of an unreleased version.
