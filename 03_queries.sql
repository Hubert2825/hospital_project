-- Hospital queries

-- Patient 1 appointment history
SELECT a.appointment_id, a.starts_at, d.first_name || ' ' || d.last_name AS doctor,
       a.status, a.reason
FROM appointments a
JOIN doctors d USING (doctor_id)
WHERE a.patient_id = 1
ORDER BY a.starts_at DESC;

-- Doctor 1 appointments
SELECT a.appointment_id, a.starts_at, p.first_name || ' ' || p.last_name AS patient, a.status
FROM appointments a
JOIN patients p USING (patient_id)
WHERE a.doctor_id = 1
ORDER BY a.starts_at;

-- Doctors with the most appointments
SELECT d.doctor_id, d.first_name || ' ' || d.last_name AS doctor, count(*) AS appointments
FROM appointments a
JOIN doctors d USING (doctor_id)
GROUP BY d.doctor_id
ORDER BY appointments DESC
LIMIT 5;

-- Revenue by department
SELECT dp.name AS department, sum(b.total_amount) AS billed, sum(b.amount_paid) AS collected
FROM bills b
JOIN consultations c USING (consultation_id)
JOIN appointments a USING (appointment_id)
JOIN doctors d USING (doctor_id)
JOIN departments dp USING (department_id)
GROUP BY dp.department_id
ORDER BY billed DESC;

-- Patients with outstanding bills
SELECT p.patient_id, p.first_name || ' ' || p.last_name AS patient, p.phone,
       sum(b.balance) AS amount_owed
FROM bills b
JOIN consultations c USING (consultation_id)
JOIN appointments a USING (appointment_id)
JOIN patients p USING (patient_id)
WHERE b.balance > 0
GROUP BY p.patient_id
ORDER BY amount_owed DESC;

-- Patients with more than three completed visits
SELECT p.patient_id, p.first_name || ' ' || p.last_name AS patient, count(*) AS visits
FROM appointments a
JOIN patients p USING (patient_id)
WHERE a.status = 'completed'
GROUP BY p.patient_id
HAVING count(*) > 3
ORDER BY visits DESC;

-- Monthly revenue and running total
WITH monthly AS (
    SELECT date_trunc('month', paid_at)::date AS month, sum(amount) AS revenue
    FROM payments
    GROUP BY 1
)
SELECT to_char(month, 'YYYY-MM') AS month, revenue,
       sum(revenue) OVER (ORDER BY month) AS running_total
FROM monthly
ORDER BY 1;

-- Doctors ranked by consultation count
SELECT RANK() OVER (ORDER BY count(*) DESC) AS rank,
       d.first_name || ' ' || d.last_name AS doctor, count(*) AS consultations
FROM consultations c
JOIN appointments a USING (appointment_id)
JOIN doctors d USING (doctor_id)
GROUP BY d.doctor_id
ORDER BY rank;

-- Average consultation charge by department
SELECT dp.name AS department, round(avg(bi.unit_price), 2) AS average_charge
FROM bill_items bi
JOIN bills b USING (bill_id)
JOIN consultations c USING (consultation_id)
JOIN appointments a USING (appointment_id)
JOIN doctors d USING (doctor_id)
JOIN departments dp USING (department_id)
WHERE bi.description = 'Consultation fee'
GROUP BY dp.department_id
ORDER BY average_charge DESC;

-- Incomplete appointments
SELECT appointment_id, patient_id, doctor_id, starts_at, status
FROM appointments
WHERE status <> 'completed'
ORDER BY starts_at;
