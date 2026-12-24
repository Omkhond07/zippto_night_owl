-- Cleaning
CREATE OR REPLACE VIEW raw AS
SELECT * FROM read_csv('orders.csv', header=true, types={'created_at':'VARCHAR'});

CREATE OR REPLACE TABLE clean AS
SELECT * REPLACE (
  CASE lower(trim(city))
    WHEN 'bengaluru' THEN 'Bengaluru' WHEN 'bangalore' THEN 'Bengaluru' WHEN 'blr' THEN 'Bengaluru'
    WHEN 'mumbai' THEN 'Mumbai' WHEN 'bombay' THEN 'Mumbai'
    WHEN 'gurugram' THEN 'Gurugram' WHEN 'gurgaon' THEN 'Gurugram'
    WHEN 'hyderabad' THEN 'Hyderabad' WHEN 'hyd' THEN 'Hyderabad' END AS city),
  CAST(replace(replace(created_at,'T',' '),'Z','') AS TIMESTAMP)
    + CASE WHEN created_at LIKE '%Z' THEN INTERVAL '330 minutes' ELSE INTERVAL '0 minutes' END AS created_ist
FROM raw
QUALIFY row_number() OVER (PARTITION BY order_id ORDER BY source_system) = 1;

CREATE OR REPLACE TABLE orders AS
WITH refunds AS (
  SELECT replace(order_id,'-R','') AS order_id, -SUM(gmv) AS refund
  FROM clean WHERE status='REFUNDED' AND NOT is_test GROUP BY 1)
SELECT c.*, COALESCE(r.refund,0) AS refund, hour(created_ist) AS hr,
  CASE WHEN hour(created_ist) < 4 THEN 'night' ELSE 'day' END AS period
FROM clean c LEFT JOIN refunds r USING (order_id)
WHERE c.status='DELIVERED' AND NOT c.is_test;

CREATE OR REPLACE VIEW s AS SELECT * FROM orders WHERE created_ist >= TIMESTAMP '2026-09-28';

-- Q1
SELECT COUNT(*) AS delivered_orders FROM orders;

-- Q2
SELECT city, ROUND(SUM(gmv-refund),2) AS net_gmv FROM s GROUP BY city ORDER BY net_gmv DESC;

-- Q3
SELECT ROUND(100.0*AVG(CASE WHEN period='night' THEN 1 ELSE 0 END),2) AS night_pct FROM s;

-- Q4
SELECT period, ROUND(AVG(gmv),2) AS aov FROM s GROUP BY period;

-- Q5
SELECT period, ROUND(100.0*AVG(CASE WHEN delivered_minutes<=promised_minutes THEN 1 ELSE 0 END),2) AS on_time_pct
FROM s GROUP BY period;

-- Q6
CREATE OR REPLACE TABLE margin AS
SELECT s.city, s.period,
  0.22*(s.gmv-s.discount) + s.delivery_fee - r.rider_cost_per_order - 7 AS cm
FROM s JOIN read_csv('cost_rider_by_hour.csv') r ON s.hr = r.hour;

CREATE OR REPLACE TABLE store_cost AS
SELECT city, COUNT(*)*56*2300 AS cost FROM read_csv('stores.csv') WHERE night_enabled GROUP BY city;

SELECT period,
  ROUND((SUM(cm) - CASE WHEN period='night' THEN (SELECT SUM(cost) FROM store_cost) ELSE 0 END)/COUNT(*),2) AS cm_per_order
FROM margin GROUP BY period;

-- Q7
SELECT m.city, ROUND((SUM(m.cm)-c.cost)/COUNT(*),2) AS cm_per_night_order
FROM margin m JOIN store_cost c USING (city)
WHERE m.period='night' GROUP BY m.city, c.cost ORDER BY cm_per_night_order LIMIT 1;

-- Q8
SELECT ROUND(100.0*AVG(CASE WHEN n>=2 THEN 1 ELSE 0 END),2) AS repeat_pct
FROM (SELECT customer_id, COUNT(*) AS n FROM s WHERE period='night' GROUP BY customer_id);

-- Q9
SELECT period, ROUND(100.0*SUM(refund)/SUM(gmv),2) AS refund_pct FROM s GROUP BY period;

-- Q10
SELECT COUNT(*) - COUNT(DISTINCT order_id) AS duplicate_rows FROM raw;

-- Q11
SELECT COUNT(*) AS utc_rows FROM raw WHERE created_at LIKE '%Z';

-- Q12
WITH o AS (SELECT customer_id, COUNT(*) AS n FROM s WHERE period='night' GROUP BY customer_id),
g AS (SELECT e.experiment_group AS grp, AVG(COALESCE(o.n,0)) AS v
      FROM read_csv('experiment_assignment.csv') e LEFT JOIN o USING (customer_id) GROUP BY 1)
SELECT f.v AS free_delivery, c.v AS control, ROUND(100*(f.v/c.v-1),2) AS lift_pct
FROM g f, g c WHERE f.grp='free_delivery' AND c.grp='control';
