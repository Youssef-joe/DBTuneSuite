-- 10^7-row employees table for the pooling experiments, same layout as the 10^5 table
-- (data_generation/employees/): ssnum 1..N, hundreds1 sorted with each value repeated 100 times,
-- name/lat/longitude/hundreds2 drawn from N/100 distinct values. No indexes, like the 10^5 table.
DROP TABLE IF EXISTS employees;
CREATE TABLE employees (ssnum INT, name VARCHAR(255), lat INT, longitude INT, hundreds1 INT, hundreds2 INT);
INSERT INTO employees
SELECT g, 'name' || floor(random() * 100000)::int,
       100 + floor(random() * 100000)::int, 100 + floor(random() * 100000)::int,
       100 + (g - 1) / 100, 100 + floor(random() * 100000)::int
FROM generate_series(1, 10000000) g;
VACUUM ANALYZE employees;
SELECT count(*), max(ssnum), min(hundreds1), max(hundreds1), count(DISTINCT hundreds1),
       pg_size_pretty(pg_total_relation_size('employees')) FROM employees;
