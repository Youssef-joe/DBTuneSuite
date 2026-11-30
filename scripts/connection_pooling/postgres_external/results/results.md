# External connection pooling: results

Average response time in seconds (standard deviation), last 10 of 11 runs.
"% ok" = clients that completed; "hung" = every run hit the timeout. Speedup = no pool / mode,
shown only when the mode served at least 99% of clients.

## Workload: insert

**Threads = 10, Max Connection = Pool Size = 25**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.0144 (0.0016) |  | 0.0252 (0.0019) |  |
| Client pool (SQLAlchemy) | 0.0118 (0.0016) | 1.22× | n/a |  |
| pgagroal 2.1.0 | 0.0123 (0.00093) | 1.18× | 0.0169 (0.0016) | 1.49× |
| pgagroal (dev build) | 0.016 (0.0076) | 0.91× | 0.0183 (0.0023) | 1.38× |
| PgBouncer | 0.0126 (0.0014) | 1.15× | 0.0182 (0.0073) | 1.38× |

**Threads = 10, Max Connection = Pool Size = 50**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.0137 (0.0019) |  | 0.0257 (0.0038) |  |
| Client pool (SQLAlchemy) | 0.012 (0.0019) | 1.14× | n/a |  |
| pgagroal 2.1.0 | 0.0162 (0.0021) | 0.85× | 0.017 (0.0012) | 1.51× |
| pgagroal (dev build) | 0.0151 (0.0021) | 0.91× | 0.018 (0.0015) | 1.43× |
| PgBouncer | 0.0123 (0.0011) | 1.11× | 0.0159 (0.0013) | 1.62× |

**Threads = 10, Max Connection = Pool Size = 100**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.0158 (0.0021) |  | 0.0684 (0.0069) |  |
| Client pool (SQLAlchemy) | 0.0116 (0.0027) | 1.36× | n/a |  |
| pgagroal 2.1.0 | 0.0147 (0.0013) | 1.07× | 0.0168 (0.0014) | 4.09× |
| pgagroal (dev build) | 0.0159 (0.0031) | 0.99× | 0.0218 (0.0079) | 3.14× |
| PgBouncer | 0.0137 (0.0014) | 1.15× | 0.0159 (0.0014) | 4.30× |

**Threads = 100, Max Connection = Pool Size = 25**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.133 (0.009) |  | 1.11 (0.012), 99.8% ok |  |
| Client pool (SQLAlchemy) | 0.0695 (0.0036) | 1.91× | n/a |  |
| pgagroal 2.1.0 | 0.106 (0.0091) | 1.25× | 0.116 (0.11), 97.8% ok |  |
| pgagroal (dev build) | 0.104 (0.0045) | 1.28× | 0.0758 (0.0058) | 14.67× |
| PgBouncer | 0.101 (0.0042) | 1.31× | 0.0711 (0.0088) | 15.64× |

**Threads = 100, Max Connection = Pool Size = 50**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.132 (0.0063) |  | 0.11 (0.0072) |  |
| Client pool (SQLAlchemy) | 0.0706 (0.0063) | 1.88× | n/a |  |
| pgagroal 2.1.0 | 0.102 (0.0033) | 1.30× | 0.0748 (0.0081) | 1.47× |
| pgagroal (dev build) | 0.107 (0.0036) | 1.24× | 0.0755 (0.0027) | 1.46× |
| PgBouncer | 0.0984 (0.0018) | 1.34× | 0.0699 (0.0059) | 1.58× |

**Threads = 100, Max Connection = Pool Size = 100**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.134 (0.0058) |  | 0.362 (0.044) |  |
| Client pool (SQLAlchemy) | 0.0695 (0.0032) | 1.93× | n/a |  |
| pgagroal 2.1.0 | 0.103 (0.0019) | 1.31× | 0.0749 (0.006) | 4.83× |
| pgagroal (dev build) | 0.13 (0.0066) | 1.04× | 0.0958 (0.009) | 3.78× |
| PgBouncer | 0.0985 (0.0028) | 1.37× | 0.0699 (0.0076) | 5.18× |

**Threads = 500, Max Connection = Pool Size = 25**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.66 (0.014) |  | 11.1 (8), 99.1% ok |  |
| Client pool (SQLAlchemy) | 0.34 (0.013) | 1.94× | n/a |  |
| pgagroal 2.1.0 | 0.604 (0.23) | 1.09× | 0.348 (0.11), 96.3% ok |  |
| pgagroal (dev build) | 0.514 (0.02) | 1.28× | 0.278 (0.013) | 40.02× |
| PgBouncer | 0.494 (0.0055) | 1.34× | 0.256 (0.014) | 43.52× |

**Threads = 500, Max Connection = Pool Size = 50**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.67 (0.015) |  | 2.02 (0.42) |  |
| Client pool (SQLAlchemy) | 0.336 (0.0036) | 2.00× | n/a |  |
| pgagroal 2.1.0 | 0.502 (0.0063) | 1.34× | 0.281 (0.013), 96.9% ok |  |
| pgagroal (dev build) | 0.52 (0.0079) | 1.29× | 0.306 (0.0087) | 6.61× |
| PgBouncer | 0.497 (0.0035) | 1.35× | 0.254 (0.016) | 7.97× |

**Threads = 500, Max Connection = Pool Size = 100**

| Mode | Python client | Speedup | pgbench | Speedup |
|---|---|---|---|---|
| No pool | 0.672 (0.021) |  | 2.02 (0.17) |  |
| Client pool (SQLAlchemy) | 0.354 (0.029) | 1.90× | n/a |  |
| pgagroal 2.1.0 | 0.55 (0.14) | 1.22× | 0.286 (0.0086) | 7.08× |
| pgagroal (dev build) | 0.628 (0.059) | 1.07× | 0.404 (0.009) | 5.01× |
| PgBouncer | 0.497 (0.0045) | 1.35× | 0.249 (0.01) | 8.13× |
