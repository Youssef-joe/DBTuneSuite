# External connection pooling: results

Average response time in seconds (standard deviation), last 10 of 11 runs.
"% ok" = clients that completed; "hung" = every run hit the timeout. Speedup = no pool / mode,
shown only when the mode served at least 99% of clients.

## Workload: insert

**Threads = 10, Max Connection = Pool Size = 25**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.0141 (0.0019) |  | 0.0232 (0.0012) |  |
| Client pool (SQLAlchemy) | 0.0119 (0.002) | 1.18× | n/a |  |
| pgagroal 2.1.0 | 0.014 (0.0057) | 1.01× | 0.0167 (0.0013) | 1.39× |
| pgagroal (dev build) | 0.0147 (0.0034) | 0.96× | 0.0177 (0.0018) | 1.31× |
| PgBouncer | 0.0126 (0.0021) | 1.11× | 0.0158 (0.0015) | 1.47× |

**Threads = 10, Max Connection = Pool Size = 50**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.0141 (0.0012) |  | 0.0247 (0.0029) |  |
| Client pool (SQLAlchemy) | 0.0126 (0.00075) | 1.12× | n/a |  |
| pgagroal 2.1.0 | 0.0129 (0.00091) | 1.09× | 0.0172 (0.0014) | 1.43× |
| pgagroal (dev build) | 0.0148 (0.0023) | 0.95× | 0.0207 (0.0064) | 1.19× |
| PgBouncer | 0.0141 (0.0059) | 1.00× | 0.0161 (0.00071) | 1.53× |

**Threads = 10, Max Connection = Pool Size = 100**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.0148 (0.0022) |  | 0.0242 (0.0021) |  |
| Client pool (SQLAlchemy) | 0.0116 (0.002) | 1.27× | n/a |  |
| pgagroal 2.1.0 | 0.0117 (0.0012) | 1.27× | 0.0162 (0.00048) | 1.50× |
| pgagroal (dev build) | 0.0133 (0.0015) | 1.11× | 0.0189 (0.00075) | 1.28× |
| PgBouncer | 0.0116 (0.00079) | 1.27× | 0.0151 (0.00033) | 1.60× |

**Threads = 100, Max Connection = Pool Size = 25**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.141 (0.022) |  | 1.11 (0.018), 99.9% ok |  |
| Client pool (SQLAlchemy) | 0.0683 (0.0014) | 2.07× | n/a |  |
| pgagroal 2.1.0 | 0.155 (0.14) | 0.91× | 0.0706 (0.0071) | 15.70× |
| pgagroal (dev build) | 0.207 (0.23) | 0.68× | 0.0911 (0.033) | 12.16× |
| PgBouncer | 0.113 (0.017) | 1.25× | 0.0706 (0.008) | 15.71× |

**Threads = 100, Max Connection = Pool Size = 50**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.16 (0.028) |  | 0.154 (0.023) |  |
| Client pool (SQLAlchemy) | 0.0844 (0.017) | 1.90× | n/a |  |
| pgagroal 2.1.0 | 0.149 (0.033) | 1.08× | 0.078 (0.011), 98.2% ok |  |
| pgagroal (dev build) | 0.122 (0.016) | 1.31× | 0.102 (0.024) | 1.51× |
| PgBouncer | 0.11 (0.0044) | 1.45× | 0.07 (0.005) | 2.21× |

**Threads = 100, Max Connection = Pool Size = 100**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.136 (0.018) |  | 0.131 (0.029) |  |
| Client pool (SQLAlchemy) | 0.0965 (0.021) | 1.41× | n/a |  |
| pgagroal 2.1.0 | 0.103 (0.0024) | 1.31× | 0.0711 (0.004) | 1.84× |
| pgagroal (dev build) | 0.126 (0.0052) | 1.08× | 0.0954 (0.0044) | 1.37× |
| PgBouncer | 0.121 (0.044) | 1.12× | 0.0617 (0.004) | 2.12× |

**Threads = 500, Max Connection = Pool Size = 25**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.701 (0.035) |  | 13.8 (9), 97% ok |  |
| Client pool (SQLAlchemy) | 0.353 (0.01) | 1.99× | n/a |  |
| pgagroal 2.1.0 | 0.545 (0.022) | 1.29× | 0.329 (0.15) | 41.82× |
| pgagroal (dev build) | 0.689 (0.16) | 1.02× | 0.306 (0.016) | 45.02× |
| PgBouncer | 0.542 (0.025) | 1.29× | 0.265 (0.016) | 52.01× |

**Threads = 500, Max Connection = Pool Size = 50**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.8 (0.11) |  | 2.15 (0.46) |  |
| Client pool (SQLAlchemy) | 0.389 (0.06) | 2.06× | n/a |  |
| pgagroal 2.1.0 | 0.568 (0.039) | 1.41× | 0.269 (0.0092), 98.5% ok |  |
| pgagroal (dev build) | 0.655 (0.058) | 1.22× | 0.376 (0.043) | 5.71× |
| PgBouncer | 0.573 (0.016) | 1.40× | 0.287 (0.088) | 7.48× |

**Threads = 500, Max Connection = Pool Size = 100**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.692 (0.024) |  | 1.41 (0.026) |  |
| Client pool (SQLAlchemy) | 0.37 (0.027) | 1.87× | n/a |  |
| pgagroal 2.1.0 | 0.526 (0.014) | 1.32× | 0.285 (0.012), 97.3% ok |  |
| pgagroal (dev build) | 0.658 (0.032) | 1.05× | 0.418 (0.013) | 3.37× |
| PgBouncer | 0.566 (0.035) | 1.22× | 0.25 (0.037) | 5.63× |
