-- Compare query plans before and after indexing.
DROP INDEX IF EXISTS idx_appt_patient_time, idx_appt_doctor_time,
                     idx_payments_bill, idx_patients_phone, idx_payments_paid_at;
ANALYZE;

-- Before indexing
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM appointments WHERE patient_id = 1 ORDER BY starts_at DESC;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM appointments WHERE doctor_id = 5
  AND starts_at >= '2026-12-28' AND starts_at < '2027-01-04' ORDER BY starts_at;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM payments WHERE bill_id = 25000;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM patients WHERE phone = '0240012345';
EXPLAIN (ANALYZE, BUFFERS)
SELECT date_trunc('month', paid_at), sum(amount) FROM payments GROUP BY 1;

CREATE INDEX idx_appt_patient_time ON appointments (patient_id, starts_at DESC);
CREATE INDEX idx_appt_doctor_time  ON appointments (doctor_id, starts_at);
CREATE INDEX idx_payments_bill     ON payments (bill_id);
CREATE INDEX idx_patients_phone    ON patients (phone);
CREATE INDEX idx_payments_paid_at  ON payments (paid_at);
ANALYZE;

-- After indexing
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM appointments WHERE patient_id = 1 ORDER BY starts_at DESC;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM appointments WHERE doctor_id = 5
  AND starts_at >= '2026-12-28' AND starts_at < '2027-01-04' ORDER BY starts_at;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM payments WHERE bill_id = 25000;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM patients WHERE phone = '0240012345';
EXPLAIN (ANALYZE, BUFFERS)
SELECT date_trunc('month', paid_at), sum(amount) FROM payments GROUP BY 1;

-- Remove an unused full-table scan index.
DROP INDEX idx_payments_paid_at;
