#!/bin/bash
# === run_postgres_external.sh (PostgreSQL; external connection poolers) ===
# Usage: bash run_postgres_external.sh <dbname>
#
# Extends ../postgres/connectionpooling.sh with poolers that run as their own
# process between the clients and PostgreSQL:
#
#   simple     no pool             client -> PostgreSQL               (suite's simple.py)
#   pool       client-side pool    client(QueuePool) -> PostgreSQL    (suite's pool.py)
#   pgagroal   external pooler     client -> pgagroal -> PostgreSQL
#   pgbouncer  external pooler     client -> PgBouncer -> PostgreSQL
#   pgagroal_dev  (optional) same as pgagroal, but a development build from
#              $PGAGROAL_DEV_DIR (the install prefix, with bin/ and lib/)
#
# For every POOL_SIZES value N: PostgreSQL max_connections = N, and the pool size
# of whichever pooler is in use = N (same rule as the paper, Section 20).
# Only one pooler runs at a time: an idle pooler holds server connections and
# would take slots away from the other modes.
#
# The pooler settings users are expected to change are marked [KNOB] in
#   pgagroal/pgagroal.conf  and  pgbouncer/pgbouncer.ini
# This script copies those files to $RUN_DIR and only rewrites the pool size.

set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <dbname>"
  exit 1
fi
HERE="$(cd "$(dirname "$0")" && pwd)"

# ==== Database connection parameters (edit manually) ====
DB_NAME="$1"
DB_USER="postgres"
DB_PASS="pwd"
DB_HOST="localhost"
PG_PORT="5440"           # PostgreSQL. pgagroal 2.1.0 needs a port <= 9999 (see pgagroal.conf)
PG_BIN="${PG_BIN:-/usr/lib/postgresql/16/bin}"   # dir with pg_ctl and pgbench
PYTHON="${PYTHON:-python3}"
BASE_ROWS=${BASE_ROWS:-100000}   # rows loaded into employees (100000 or 10000000); rows above this are deleted after each run

# ==== Experiment settings ====
POOL_SIZES=(${POOL_SIZES:-25 50 100})          # pool size = max_connections
THREADS_SET=(${THREADS_SET:-10 100 500})       # concurrent clients
MODES=(${MODES:-simple pool pgagroal pgbouncer})
WORKLOADS=(${WORKLOADS:-insert})               # insert | select
CLIENTS=(${CLIENTS:-python pgbench})           # python = suite-style client; pgbench = cross-check
RUNS=${RUNS:-11}                               # first run of each cell is dropped in analysis
RUN_TIMEOUT=${RUN_TIMEOUT:-60}                 # seconds; a run that hangs is killed and recorded as timed out
# pgbench threads (-j). Default: one thread per client. pgbench connects its clients one after
# another inside each thread, and a pooler that makes a client wait for a free server connection
# during connect (pgagroal) blocks that whole thread. With fewer threads than clients, every thread
# can end up waiting while holding connections it cannot finish, and the run stalls.
PGBENCH_JOBS=${PGBENCH_JOBS:-}

PGAGROAL_DEV_DIR="${PGAGROAL_DEV_DIR:-}"       # only for MODES containing pgagroal_dev
PGAGROAL_PORT=2345
PGBOUNCER_PORT=6432
RUN_DIR="${RUN_DIR:-/tmp/dbtune_external}"
RESULTS="$HERE/results"
OUT_CSV="$RESULTS/${DB_NAME}_external_pooling.csv"

[[ -x "$PG_BIN/pg_ctl" ]] || PG_BIN="$(dirname "$(command -v pg_ctl)")"
export PGPASSWORD="$DB_PASS"
mkdir -p "$RUN_DIR" "$RESULTS"

psql_at() {  # psql_at <port> <sql>
  "$PG_BIN/psql" -h "$DB_HOST" -p "$1" -U "$DB_USER" -d "$DB_NAME" -XAtq -c "$2"
}

# ---------- PostgreSQL ----------
PGDATA_DIR=""
set_max_conn() {
  local n=$1
  [[ -n $PGDATA_DIR ]] || PGDATA_DIR=$(psql_at "$PG_PORT" "SHOW data_directory;")
  # restart first: clears any server connections left by a hung pooler, so the ALTER can connect
  "$PG_BIN/pg_ctl" -D "$PGDATA_DIR" restart -m fast -w >/dev/null
  psql_at "$PG_PORT" "ALTER SYSTEM SET max_connections = '$n';" >/dev/null
  "$PG_BIN/pg_ctl" -D "$PGDATA_DIR" restart -m fast -w >/dev/null
  echo "PostgreSQL max_connections = $(psql_at "$PG_PORT" 'SHOW max_connections;')"
}

wait_ready() {  # wait_ready <port>: a real query, since pg_isready gives false negatives via pgagroal
  for _ in $(seq 1 50); do
    psql_at "$1" "SELECT 1" >/dev/null 2>&1 && return 0
    sleep 0.2
  done
  echo "ERROR: nothing answering on port $1" >&2
  return 1
}

# ---------- pgagroal ----------
start_pgagroal() {  # start_pgagroal <pool size> [install prefix of another build]
  local n=$1 prefix=${2:-} bin=pgagroal
  [[ -n $prefix ]] && bin="$prefix/bin/pgagroal"
  sed -E "s/^max_connections = .*/max_connections = $n/; s|^log_path = .*|log_path = $RUN_DIR/pgagroal.log|; s/^port = 5440/port = $PG_PORT/" \
    "$HERE/pgagroal/pgagroal.conf" > "$RUN_DIR/pgagroal.conf"
  cp "$HERE/pgagroal/pgagroal_hba.conf" "$RUN_DIR/"
  LD_LIBRARY_PATH="${prefix:+$prefix/lib:$prefix/lib64:}${LD_LIBRARY_PATH:-}" \
    "$bin" -c "$RUN_DIR/pgagroal.conf" -a "$RUN_DIR/pgagroal_hba.conf" -d >/dev/null 2>&1 </dev/null
  wait_ready "$PGAGROAL_PORT"
}
stop_pgagroal() {
  # the process renames itself "pgagroal: main", so find it by its listening port
  local pids
  pids=$(ss -ltnpH "sport = :$PGAGROAL_PORT" 2>/dev/null | grep -oE 'pid=[0-9]+' | cut -d= -f2 | sort -u || true)
  [[ -n "$pids" ]] && kill $pids 2>/dev/null || true
  for _ in $(seq 1 50); do ss -ltnH "sport = :$PGAGROAL_PORT" | grep -q . || break; sleep 0.2; done
  # workers stuck on a hung client survive the main process and keep server connections open
  pkill -9 -f '^pgagroal' 2>/dev/null || true
  pkill -9 -x pgbench 2>/dev/null || true
  rm -f "/tmp/pgagroal.$PGAGROAL_PORT.pid" /tmp/.s.pgagroal.*
}

# ---------- PgBouncer ----------
start_pgbouncer() {
  local n=$1
  sed -E "s/^default_pool_size = .*/default_pool_size = $n/; s|^logfile = .*|logfile = $RUN_DIR/pgbouncer.log|; s|^pidfile = .*|pidfile = $RUN_DIR/pgbouncer.pid|; s/port=5440/port=$PG_PORT/" \
    "$HERE/pgbouncer/pgbouncer.ini" > "$RUN_DIR/pgbouncer.ini"
  cp "$HERE/pgbouncer/userlist.txt" "$RUN_DIR/"
  (cd "$RUN_DIR" && pgbouncer -d pgbouncer.ini)
  wait_ready "$PGBOUNCER_PORT"
}
stop_pgbouncer() {
  [[ -f "$RUN_DIR/pgbouncer.pid" ]] && kill "$(cat "$RUN_DIR/pgbouncer.pid")" 2>/dev/null || true
  for _ in $(seq 1 50); do ss -ltnH "sport = :$PGBOUNCER_PORT" | grep -q . || break; sleep 0.2; done
}

mode_port() {
  case "$1" in
    simple|pool) echo "$PG_PORT" ;;
    pgagroal|pgagroal_dev) echo "$PGAGROAL_PORT" ;;
    pgbouncer)   echo "$PGBOUNCER_PORT" ;;
  esac
}

# ---------- one measurement ----------
run_python() {  # run_python <mode> <size> <threads> <workload> <run>
  local mode=$1 n=$2 t=$3 wl=$4 r=$5 cp=none
  [[ $mode == pool ]] && cp=queue
  timeout "$RUN_TIMEOUT" "$PYTHON" "$HERE/client.py" --db "$DB_NAME" --user "$DB_USER" --password "$DB_PASS" \
    --host "$DB_HOST" --port "$(mode_port "$mode")" --threads "$t" --pool-or-max-conn "$n" \
    --client-pool "$cp" --pool-size "$n" --mode "$mode" --workload "$wl" --run "$r" --out "$OUT_CSV"
  local rc=$?
  if [[ $rc == 124 ]]; then
    # hung: record it (0 successes, response_time = the timeout) so it shows up in the analysis
    [[ -f "$OUT_CSV" ]] || echo "execution_time,response_time,mode,pool_or_max_conn,threads,workload,client,run,successes,retries,gave_up,lat_mean,lat_p50,lat_p95,lat_max,status" > "$OUT_CSV"
    echo ",$RUN_TIMEOUT,$mode,$n,$t,$wl,python,$r,0,,$t,,,,,timeout" >> "$OUT_CSV"
    echo "  TIMEOUT after ${RUN_TIMEOUT}s"
    timeout 20 "$PG_BIN/psql" -h "$DB_HOST" -p "$(mode_port "$mode")" -U "$DB_USER" -d "$DB_NAME" -XAtqc "DELETE FROM employees WHERE ssnum > $BASE_ROWS;" >/dev/null 2>&1 || true
  fi
  return $rc
}

run_pgbench() {  # run_pgbench <mode> <size> <threads> <workload> <run>
  local mode=$1 n=$2 t=$3 wl=$4 r=$5 port j out t0 t1 ok failed stats
  port=$(mode_port "$mode")
  j=${PGBENCH_JOBS:-$t}; (( j > t )) && j=$t
  rm -rf "$RUN_DIR/pgb" && mkdir -p "$RUN_DIR/pgb"
  t0=$(date +%s.%N)
  # -C: new connection per transaction (= no client pool); -t 1: one transaction per client
  local prc=0
  out=$(cd "$RUN_DIR/pgb" && timeout "$RUN_TIMEOUT" "$PG_BIN/pgbench" -n -C -l -c "$t" -j "$j" -t 1 \
        -f "$HERE/pgbench_${wl}.sql" -h "$DB_HOST" -p "$port" -U "$DB_USER" "$DB_NAME" 2>&1) || prc=$?
  t1=$(date +%s.%N)
  ok=$(grep -oE 'actually processed: [0-9]+' <<<"$out" | grep -oE '[0-9]+$' || echo 0)   # 0 if pgbench was killed by the timeout
  failed=$(( t - ok ))
  # per-transaction latencies (us) from pgbench -l logs -> mean/p50/p95/max in seconds
  stats=$(cat "$RUN_DIR"/pgb/pgbench_log.* 2>/dev/null | awk '$3 ~ /^[0-9]+$/ {print $3/1e6}' | sort -g | awk '
    {a[NR]=$1; s+=$1} END { if (NR==0) {print ",,,"; exit}
      p50=a[int((NR-1)*0.50)+1]; p95=a[int((NR-1)*0.95)+1];
      printf "%.6f,%.6f,%.6f,%.6f", s/NR, p50, p95, a[NR] }')
  [[ $wl == insert ]] && { timeout 20 "$PG_BIN/psql" -h "$DB_HOST" -p "$port" -U "$DB_USER" -d "$DB_NAME" -XAtqc "DELETE FROM employees WHERE ssnum > $BASE_ROWS;" >/dev/null 2>&1 || true; }
  [[ -f "$OUT_CSV" ]] || echo "execution_time,response_time,mode,pool_or_max_conn,threads,workload,client,run,successes,retries,gave_up,lat_mean,lat_p50,lat_p95,lat_max,status" > "$OUT_CSV"
  printf ',%.6f,%s,%s,%s,%s,pgbench,%s,%s,0,%s,%s,%s\n' "$(awk -v a="$t0" -v b="$t1" 'BEGIN{print b-a}')" "$mode" "$n" "$t" "$wl" "$r" "$ok" "$failed" "$stats" "$([[ $prc == 124 ]] && echo timeout || echo ok)" >> "$OUT_CSV"
  printf 'PGBENCH   | %s | %s | threads=%s | size=%s | ok=%s/%s%s\n' "$mode" "$wl" "$t" "$n" "$ok" "$t" "$([[ $prc == 124 ]] && echo "  TIMEOUT after ${RUN_TIMEOUT}s")"
  [[ $prc == 124 ]] && return 124
  return 0
}

# ---------- record the environment once ----------
{
  echo "date: $(date -Is)"
  echo "host: $(uname -srm), $(nproc) cpus, $(free -g | awk '/Mem:/{print $2}') GiB"
  psql_at "$PG_PORT" "SELECT version();"
  echo "pgagroal: $(pgagroal --version 2>&1 | head -1 || true)"
  [[ -n $PGAGROAL_DEV_DIR ]] && echo "pgagroal_dev: $(LD_LIBRARY_PATH="$PGAGROAL_DEV_DIR/lib:$PGAGROAL_DEV_DIR/lib64" "$PGAGROAL_DEV_DIR/bin/pgagroal" --version 2>&1 | head -1 || true) ($PGAGROAL_DEV_DIR)"
  echo "pgbouncer: $(pgbouncer --version 2>&1 | head -1)"
  echo "python: $("$PYTHON" -c 'import sys,sqlalchemy; print(sys.version.split()[0], "sqlalchemy", sqlalchemy.__version__)')"
  echo "POOL_SIZES=${POOL_SIZES[*]} THREADS_SET=${THREADS_SET[*]} MODES=${MODES[*]} WORKLOADS=${WORKLOADS[*]} CLIENTS=${CLIENTS[*]} RUNS=$RUNS PGBENCH_JOBS=${PGBENCH_JOBS:-clients}"
  echo
} >> "$RESULTS/${DB_NAME}_external_env.txt"   # appended, like the results: one block per invocation

echo "=== External pooling benchmark on PostgreSQL DB: ${DB_NAME} ==="
stop_pgagroal; stop_pgbouncer

for N in "${POOL_SIZES[@]}"; do
  set_max_conn "$N"
  for MODE in "${MODES[@]}"; do
    case "$MODE" in
      pgagroal)  start_pgagroal "$N" ;;
      pgagroal_dev)
        [[ -x "$PGAGROAL_DEV_DIR/bin/pgagroal" ]] || { echo "ERROR: set PGAGROAL_DEV_DIR for mode pgagroal_dev" >&2; exit 1; }
        start_pgagroal "$N" "$PGAGROAL_DEV_DIR" ;;
      pgbouncer) start_pgbouncer "$N" ;;
    esac
    for CLIENT in "${CLIENTS[@]}"; do
      # pgbench has no in-process pool; "pool" mode is the python client only
      [[ $CLIENT == pgbench && $MODE == pool ]] && continue
      for WL in "${WORKLOADS[@]}"; do
        for NT in "${THREADS_SET[@]}"; do
          timeouts=0
          for i in $(seq 1 "$RUNS"); do
            if (( timeouts >= 2 )); then
              # the cell hangs every time: don't spend RUN_TIMEOUT on each remaining run
              echo "Run #$i  SKIPPED ($MODE $CLIENT threads=$NT: 2 timeouts in a row)"
              echo ",,$MODE,$N,$NT,$WL,$CLIENT,$i,0,,$NT,,,,,skipped" >> "$OUT_CSV"
              continue
            fi
            echo -n "Run #$i  "
            if "run_$CLIENT" "$MODE" "$N" "$NT" "$WL" "$i"; then
              timeouts=0
            else
              rc=$?
              [[ $rc == 124 ]] && timeouts=$((timeouts + 1)) || echo "  run FAILED (client exit $rc)"
            fi
          done
        done
      done
    done
    case "$MODE" in
      pgagroal|pgagroal_dev) stop_pgagroal ;;
      pgbouncer) stop_pgbouncer ;;
    esac
  done
done

echo "=== All runs complete: $OUT_CSV ==="
