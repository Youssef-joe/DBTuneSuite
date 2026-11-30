# === client.py (PostgreSQL; external pooler experiment) ===
# Same workload and timing as ../postgres/simple.py and ../postgres/pool.py, in one file,
# plus the numbers those scripts drop: successes, retries, and per-thread latency.
#
#   --client-pool none   -> SQLAlchemy NullPool  (new connection per thread, like simple.py)
#   --client-pool queue  -> SQLAlchemy QueuePool (pool in this process, like pool.py)
#
# Point --port at PostgreSQL itself, or at an external pooler (pgagroal / PgBouncer);
# --mode is only the label written to the CSV.

import argparse
import csv
import random
import threading
import time
from pathlib import Path

import numpy as np
from sqlalchemy import create_engine, text
from sqlalchemy.pool import NullPool, QueuePool

MAX_ATTEMPTS = 2000  # same retry budget as the suite's simple.py / pool.py

CSV_HEADER = [
    # first five columns are identical to the suite's {db}_pooling.csv
    "execution_time", "response_time", "mode", "pool_or_max_conn", "threads",
    # added here
    "workload", "client", "run", "successes", "retries", "gave_up",
    "lat_mean", "lat_p50", "lat_p95", "lat_max", "status",
]


def parse_args():
    ap = argparse.ArgumentParser(description="PostgreSQL pooling benchmark client (direct or via external pooler)")
    ap.add_argument("--db", required=True)
    ap.add_argument("--user", required=True)
    ap.add_argument("--password", default="")
    ap.add_argument("--host", required=True)
    ap.add_argument("--port", type=int, required=True)
    ap.add_argument("--threads", type=int, required=True)
    ap.add_argument("--pool-or-max-conn", type=int, required=True, help="Recorded pool size / max_connections")
    ap.add_argument("--client-pool", choices=["none", "queue"], default="none")
    ap.add_argument("--pool-size", type=int, default=0, help="QueuePool size (client-pool=queue)")
    ap.add_argument("--mode", required=True, help="Label for the CSV: simple | pool | pgagroal | pgbouncer")
    ap.add_argument("--workload", choices=["insert", "select"], default="insert")
    ap.add_argument("--run", type=int, default=0)
    ap.add_argument("--out", required=True, help="CSV file to append to")
    return ap.parse_args()


def make_engine(args):
    url = f"postgresql+psycopg2://{args.user}:{args.password}@{args.host}:{args.port}/{args.db}"
    if args.client_pool == "queue":
        # identical settings to the suite's pool.py
        return create_engine(url, poolclass=QueuePool, pool_size=args.pool_size,
                             max_overflow=0, pool_timeout=None, pool_recycle=1800)
    return create_engine(url, poolclass=NullPool)


def insert_query(start_ssnum):
    # identical to the suite's generate_insert_query: one 5-row INSERT
    values = []
    for i in range(5):
        s = start_ssnum + i + 1
        values.append(f"({s}, 'Employee_{s}', {random.randint(0, 9999)}, "
                      f"{random.randint(0, 9999)}, {random.randint(0, 100)}, {random.randint(0, 100)})")
    return ("INSERT INTO employees (ssnum, name, lat, longitude, hundreds1, hundreds2) VALUES "
            + ", ".join(values))


def select_query(max_ssnum):
    return f"SELECT * FROM employees WHERE ssnum = {random.randint(1, max_ssnum)}"


def worker(engine, query, is_write, out, lock):
    attempts = 0
    t0 = time.perf_counter()
    while attempts < MAX_ATTEMPTS:
        attempts += 1
        try:
            with engine.connect() as conn:
                result = conn.execute(text(query))
                if not is_write:
                    result.fetchall()
                conn.commit()
            with lock:
                out["lat"].append(time.perf_counter() - t0)
                out["retries"] += attempts - 1
            return
        except Exception:
            pass
    with lock:
        out["gave_up"] += 1
        out["retries"] += attempts - 1


def main():
    args = parse_args()
    engine = make_engine(args)

    with engine.connect() as conn:
        base = conn.execute(text("SELECT COALESCE(MAX(ssnum), 0) FROM employees")).scalar()

    is_write = args.workload == "insert"
    queries = [insert_query(base + i * 5) if is_write else select_query(base) for i in range(args.threads)]

    out = {"lat": [], "retries": 0, "gave_up": 0}
    lock = threading.Lock()
    threads = [threading.Thread(target=worker, args=(engine, q, is_write, out, lock)) for q in queries]

    t0, c0 = time.perf_counter(), time.process_time()
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    wall, cpu = time.perf_counter() - t0, time.process_time() - c0

    if is_write:
        with engine.connect() as conn:
            conn.execute(text("DELETE FROM employees WHERE ssnum > :b"), {"b": base})
            conn.commit()
    engine.dispose()

    lat = np.array(out["lat"]) if out["lat"] else np.array([np.nan])
    ok = len(out["lat"])
    print(f"{args.mode.upper():9s} | {args.workload} | threads={args.threads} | size={args.pool_or_max_conn} "
          f"| wall={wall:.4f}s | ok={ok}/{args.threads} retries={out['retries']} gave_up={out['gave_up']}")

    path = Path(args.out)
    path.parent.mkdir(parents=True, exist_ok=True)
    new = not path.exists()
    with open(path, "a", newline="") as f:
        w = csv.writer(f)
        if new:
            w.writerow(CSV_HEADER)
        w.writerow([f"{cpu:.6f}", f"{wall:.6f}", args.mode, args.pool_or_max_conn, args.threads,
                    args.workload, "python", args.run, ok, out["retries"], out["gave_up"],
                    f"{np.nanmean(lat):.6f}", f"{np.nanpercentile(lat, 50):.6f}",
                    f"{np.nanpercentile(lat, 95):.6f}", f"{np.nanmax(lat):.6f}", "ok"])


if __name__ == "__main__":
    main()
