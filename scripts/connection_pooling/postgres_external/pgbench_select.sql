-- pgbench version of the read workload: one point SELECT by ssnum per client.
\set s random(1, 100000)
SELECT * FROM employees WHERE ssnum = :s;
