-- pgbench version of the suite's workload: one 5-row INSERT into employees per client.
-- ssnum values are drawn above the loaded rows (10^5 or 10^7); the runner deletes them after each run.
-- (SQL random(min,max) needs PostgreSQL 17, so the other columns use random()*k.)
\set s random(100000000, 2000000000)
INSERT INTO employees (ssnum, name, lat, longitude, hundreds1, hundreds2) VALUES
  (:s + 1, 'Employee', (random()*9999)::int, (random()*9999)::int, (random()*100)::int, (random()*100)::int),
  (:s + 2, 'Employee', (random()*9999)::int, (random()*9999)::int, (random()*100)::int, (random()*100)::int),
  (:s + 3, 'Employee', (random()*9999)::int, (random()*9999)::int, (random()*100)::int, (random()*100)::int),
  (:s + 4, 'Employee', (random()*9999)::int, (random()*9999)::int, (random()*100)::int, (random()*100)::int),
  (:s + 5, 'Employee', (random()*9999)::int, (random()*9999)::int, (random()*100)::int, (random()*100)::int);
