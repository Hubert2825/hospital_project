-- Warm each query, then show its execution plan.
-- Q1: one patient's appointment history
SELECT * FROM appointments WHERE patient_id = 1 ORDER BY starts_at DESC;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM appointments WHERE patient_id = 1 ORDER BY starts_at DESC;

-- Q2: one doctor's schedule for a week
SELECT * FROM appointments WHERE doctor_id = 5
  AND starts_at >= '2026-12-28' AND starts_at < '2027-01-04' ORDER BY starts_at;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM appointments WHERE doctor_id = 5
  AND starts_at >= '2026-12-28' AND starts_at < '2027-01-04' ORDER BY starts_at;

-- Q3: payments made on one bill
SELECT * FROM payments WHERE bill_id = 25000;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM payments WHERE bill_id = 25000;

-- Q4: find a patient by phone number
SELECT * FROM patients WHERE phone = '0240012345';
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM patients WHERE phone = '0240012345';

-- Q5: monthly revenue (reads every payment)
SELECT date_trunc('month', paid_at), sum(amount) FROM payments GROUP BY 1;
EXPLAIN (ANALYZE, BUFFERS)
SELECT date_trunc('month', paid_at), sum(amount) FROM payments GROUP BY 1;
