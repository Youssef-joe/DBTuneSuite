# === analyze.py (PostgreSQL; external pooler experiment) ===
# Turns results/<db>_external_pooling.csv into the paper's reporting format:
#   - "Average response time (Standard deviation)" tables, one block per (threads, pool size), like Table 54
#   - success counts (the suite's own scripts don't record them)
#   - speedup of each pooled mode over "simple" (no pool)
#   - one figure: response time per mode at the chosen pool size, Python client vs pgbench
# Usage: python analyze.py results/employees_external_pooling.csv [--pool 25] [--out results/]
# Convention (paper, Section 4 / suite readme): 11 runs per cell, the first is dropped.

import argparse
from pathlib import Path

import numpy as np
import pandas as pd

MODES = ["simple", "pool", "pgagroal", "pgagroal_dev", "pgbouncer"]
LABEL = {"simple": "No pool", "pool": "Client pool (SQLAlchemy)", "pgagroal": "pgagroal 2.1.0",
         "pgagroal_dev": "pgagroal (dev build)", "pgbouncer": "PgBouncer"}
# categorical slots 1-4 of the validated reference palette, fixed order by mode
COLOR = {"simple": "#257de0", "pool": "#f47230", "pgagroal": "#00b894", "pgagroal_dev": "#8e5bd9",
         "pgbouncer": "#f2a600"}
INK, INK2, GRID, AXIS = "#191919", "#666666", "#e7e7e7", "#c2c2c2"


def load(path):
    d = pd.read_csv(path)
    if "status" not in d:
        d["status"] = "ok"
    d["status"] = d["status"].fillna("ok")
    # runner versions up to 2026-11-29 18:21 wrote timeout/skipped rows one column short,
    # so the marker landed in lat_max: move it back to status
    for col in ["lat_max"]:
        bad = d[col].astype(str).isin(["timeout", "skipped"])
        d.loc[bad, "status"] = d.loc[bad, col]
        d.loc[bad, col] = np.nan
    for col in ["response_time", "lat_mean", "lat_p50", "lat_p95", "lat_max"]:
        d[col] = pd.to_numeric(d[col], errors="coerce")
    keys = ["client", "workload", "mode", "pool_or_max_conn", "threads"]
    d = d[d["run"] > 1].copy()            # drop the first run of each cell
    return d, keys


def summarize(d, keys):
    rows = []
    for k, g in d.groupby(keys):
        ok = g[g["status"] == "ok"]
        rt = ok["response_time"].astype(float)
        rows.append(dict(zip(keys, k)) | {
            "runs": len(g),
            "ok_runs": len(ok),
            "timeouts": int((g["status"] != "ok").sum()),
            "mean": rt.mean() if len(rt) else np.nan,
            "sd": rt.std(ddof=1) if len(rt) > 1 else np.nan,
            "success_pct": 100.0 * g["successes"].sum() / (g["threads"] * 1).sum(),
            "retries": g["retries"].fillna(0).sum(),
            "p95": ok["lat_p95"].astype(float).mean() if len(ok) else np.nan,
        })
    s = pd.DataFrame(rows)
    base = s[s["mode"] == "simple"].set_index(["client", "workload", "pool_or_max_conn", "threads"])["mean"]
    s["speedup"] = [
        base.get((r.client, r.workload, r.pool_or_max_conn, r.threads), np.nan) / r["mean"]
        if r["mode"] != "simple" else np.nan for _, r in s.iterrows()]
    return s


def fmt_cell(r):
    if r["ok_runs"] == 0:
        return "hung (all runs timed out)"
    sd = "" if np.isnan(r["sd"]) else f" ({r['sd']:.2g})"
    txt = f"{r['mean']:.3g}{sd}"
    if r["success_pct"] < 99.95:
        txt += f", {min(r['success_pct'], 99.9):.3g}% ok"
    if r["timeouts"]:
        txt += f", {r['timeouts']} timeouts"
    return txt


def tables(s, workload):
    out = []
    s = s[s["workload"] == workload]
    for t in sorted(s["threads"].unique()):
        for n in sorted(s["pool_or_max_conn"].unique()):
            out.append(f"\n**Threads = {t}, Max Connection = Pool Size = {n}**\n")
            out.append("| Mode | Python client | Speedup | pgbench | Speedup |")
            out.append("|---|---|---|---|---|")
            for m in [m for m in MODES if m in set(s["mode"])]:
                cells = []
                for c in ["python", "pgbench"]:
                    r = s[(s["mode"] == m) & (s["client"] == c) & (s["threads"] == t) & (s["pool_or_max_conn"] == n)]
                    if r.empty:
                        cells += ["n/a", ""]
                        continue
                    r = r.iloc[0]
                    # no speedup for a mode that left clients unserved: its time covers less work
                    sp = "" if np.isnan(r["speedup"]) or r["ok_runs"] == 0 or r["success_pct"] < 99 else f"{r['speedup']:.2f}×"
                    cells += [fmt_cell(r), sp]
                out.append(f"| {LABEL[m]} | " + " | ".join(cells) + " |")
    return "\n".join(out)


def figure(s, workload, pool, path):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    s = s[(s["workload"] == workload) & (s["pool_or_max_conn"] == pool)]
    threads = sorted(s["threads"].unique())
    clients = [c for c in ["python", "pgbench"] if c in set(s["client"])]
    fig, axes = plt.subplots(len(clients), len(threads), figsize=(3.4 * len(threads), 3.0 * len(clients)),
                             squeeze=False, facecolor="white")
    for i, c in enumerate(clients):
        for j, t in enumerate(threads):
            ax = axes[i][j]
            sub = s[(s["client"] == c) & (s["threads"] == t)].set_index("mode")
            present = [m for m in MODES if m in sub.index]
            x = np.arange(len(present))
            ymax = np.nanmax([sub.loc[m, "mean"] + np.nan_to_num(sub.loc[m, "sd"]) for m in present] + [1e-9])
            for k, m in enumerate(present):
                r = sub.loc[m]
                if r["ok_runs"] == 0:
                    ax.bar(k, ymax * 0.98, width=0.7, color="white", edgecolor=COLOR[m], hatch="///", linewidth=1)
                    ax.text(k, ymax * 0.5, "hung", ha="center", va="center", color=INK, fontsize=8, rotation=90)
                    continue
                ax.bar(k, r["mean"], width=0.7, color=COLOR[m], edgecolor="white", linewidth=2)
                if not np.isnan(r["sd"]):
                    ax.errorbar(k, r["mean"], yerr=r["sd"], color=INK2, capsize=2, linewidth=1)
                top = r["mean"] + np.nan_to_num(r["sd"])
                if r["mean"] < ymax * 0.08:   # bar too short to read: print its value
                    ax.text(k, top + ymax * 0.03, f"{r['mean']:.2g} s", ha="center", va="bottom", color=INK2, fontsize=7)
                    top += ymax * 0.09
                if r["success_pct"] < 99.95:
                    ax.text(k, top + ymax * 0.03, f"{min(r['success_pct'], 99.9):.3g}%\nok",
                            ha="center", va="bottom", color=INK, fontsize=7)
            ax.set_xticks(x, [LABEL[m].replace(" (SQLAlchemy)", "") for m in present], rotation=30, ha="right",
                          fontsize=8, color=INK2)
            ax.set_ylim(0, ymax * 1.3)
            ax.set_title(f"{'Python client' if c == 'python' else 'pgbench'}, {t} threads", fontsize=9, color=INK)
            if j == 0:
                ax.set_ylabel("Mean response time (s)", fontsize=8, color=INK2)
            ax.tick_params(axis="y", labelsize=8, colors=INK2)
            ax.grid(axis="y", color=GRID, linewidth=0.6)
            ax.set_axisbelow(True)
            for sp in ["top", "right", "left"]:
                ax.spines[sp].set_visible(False)
            ax.spines["bottom"].set_color(AXIS)
    fig.suptitle(f"PostgreSQL 16, {workload} workload, pool size = max_connections = {pool} "
                 f"(mean ± SD of 10 runs; % = clients served)", fontsize=9, color=INK)
    fig.tight_layout()
    fig.savefig(path, dpi=200)
    print(f"figure: {path}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("csv")
    ap.add_argument("--pool", type=int, default=25)
    ap.add_argument("--out", default=None)
    a = ap.parse_args()
    out = Path(a.out or Path(a.csv).parent)
    d, keys = load(a.csv)
    s = summarize(d, keys)
    s.round(6).to_csv(out / "summary.csv", index=False)
    md = ["# External connection pooling: results",
          "",
          "Average response time in seconds (standard deviation), last 10 of 11 runs.",
          "\"% ok\" = clients that completed; \"hung\" = every run hit the timeout. Speedup = no pool / mode,",
          "shown only when the mode served at least 99% of clients."]
    for wl in sorted(s["workload"].unique()):
        md += [f"\n## Workload: {wl}", tables(s, wl)]
        figure(s, wl, a.pool, out / f"pooling_{wl}_pool{a.pool}.png")
    (out / "results.md").write_text("\n".join(md) + "\n")
    print(f"tables: {out / 'results.md'}\nsummary: {out / 'summary.csv'}")


if __name__ == "__main__":
    main()
