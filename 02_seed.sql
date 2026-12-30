-- Insert deterministic demo data. The reference date is 2026-12-28.
BEGIN;
SET LOCAL timezone = 'UTC';

INSERT INTO departments (name, consultation_fee) VALUES
 ('General Medicine',100), ('Paediatrics',120), ('Obstetrics and Gynaecology',180),
 ('Surgery',250), ('Cardiology',300), ('Orthopaedics',220), ('Dermatology',150), ('ENT',140);

CREATE TEMP TABLE names ON COMMIT DROP AS
SELECT ARRAY['Kwame','Ama','Kofi','Akosua','Yaw','Abena','Kojo','Efua','Kwabena','Adwoa',
             'Fiifi','Esi','Nana','Afia','Selorm','Dzifa','Mawuli','Araba','Kweku','Yaa'] AS f,
       ARRAY['Mensah','Owusu','Boateng','Asante','Agyeman','Appiah','Ofori','Quaye','Tetteh','Lamptey',
             'Addo','Amoah','Darko','Acheampong','Agbeko','Nyarko','Sarpong','Ansah','Frimpong'] AS l;

INSERT INTO doctors (department_id, first_name, last_name, license_no, phone, email)
SELECT (g - 1) % 8 + 1, f[(g * 3) % 20 + 1], l[(g * 7) % 19 + 1],
       'MDC-' || lpad(g::text, 5, '0'), '055' || lpad(g::text, 7, '0'),
       'doctor' || g || '@hospital.example'
FROM generate_series(1, 40) g, names;

INSERT INTO patients (national_id, first_name, last_name, date_of_birth, sex, phone, address, registered_at)
SELECT 'GHA-' || lpad(g::text, 9, '0') || '-' || g % 10,
       f[g % 20 + 1], l[g % 19 + 1],
       date '1945-01-01' + (g * 37) % 26000,
       (CASE WHEN g % 2 = 0 THEN 'male' ELSE 'female' END)::sex_type,
       '024' || lpad(g::text, 7, '0'),
       (ARRAY['Legon','Madina','Osu','Adenta','Dansoman','Spintex','Achimota','Tema'])[g % 8 + 1] || ', Accra',
       timestamptz '2025-01-01' + (g % 360) * interval '1 day'
FROM generate_series(1, 20000) g, names;

INSERT INTO users (email, password_hash, role, doctor_id)
VALUES ('admin@hospital.example', crypt('ChangeMe!2026', gen_salt('bf')), 'administrator', NULL),
       ('reception@hospital.example', crypt('ChangeMe!2026', gen_salt('bf')), 'receptionist', NULL);
INSERT INTO users (email, password_hash, role, doctor_id)
SELECT email, crypt('ChangeMe!2026', gen_salt('bf')), 'doctor', doctor_id FROM doctors;

-- Generate appointments.
INSERT INTO appointments (patient_id, doctor_id, starts_at, ends_at, status, reason)
SELECT CASE WHEN g % 4 = 0 THEN (g / 4) % 2000 + 1
            ELSE 2001 + (g::bigint * 7919 % 18000)::int END,
       d, t, t + interval '30 minutes',
       (CASE WHEN t >= timestamptz '2026-12-28' THEN 'scheduled'
             WHEN g % 17 = 0 THEN 'cancelled'
             WHEN g % 23 = 0 THEN 'no_show'
             ELSE 'completed' END)::appointment_status,
       (ARRAY['Fever','Check-up','Follow-up','Headache','Pain','Rash','Cough'])[g % 7 + 1]
FROM generate_series(1, 65000) g
CROSS JOIN LATERAL (
    SELECT (g - 1) % 40 + 1 AS d,
           timestamptz '2026-01-01 09:00' + ((g - 1) / 160) * interval '1 day'
             + (((g - 1) / 40) % 4) * interval '2 hours' AS t
) s
WHERE ((g - 1) / 160) % (d + 2) <> 0;

INSERT INTO consultations (appointment_id, consulted_at, diagnosis, notes)
SELECT appointment_id, starts_at,
       (ARRAY['Malaria','Hypertension','Upper respiratory infection','Gastritis',
              'Dermatitis','Sprain','Routine review'])[appointment_id % 7 + 1],
       'Synthetic consultation note'
FROM appointments WHERE status = 'completed' ORDER BY appointment_id;

INSERT INTO medications (name, strength, unit_price) VALUES
 ('Paracetamol','500 mg',0.50), ('Amoxicillin','500 mg',1.50), ('Artemether-Lumefantrine','20/120 mg',2.00),
 ('Amlodipine','5 mg',1.00), ('Omeprazole','20 mg',1.20), ('Ibuprofen','400 mg',0.80),
 ('Cetirizine','10 mg',0.70), ('Metformin','500 mg',0.90);

INSERT INTO prescriptions (consultation_id, issued_at)
SELECT consultation_id, consulted_at FROM consultations WHERE consultation_id % 5 <> 0;

INSERT INTO prescription_items (prescription_id, medication_id, dosage, frequency, duration_days, quantity)
SELECT prescription_id, prescription_id % 8 + 1, '1 tablet', 'Three times daily', 5, 15
FROM prescriptions;

INSERT INTO bills (consultation_id, issued_at)
SELECT consultation_id, consulted_at FROM consultations ORDER BY consultation_id;

INSERT INTO bill_items (bill_id, description, quantity, unit_price)
SELECT b.bill_id, 'Consultation fee', 1, dp.consultation_fee
FROM bills b
JOIN consultations c USING (consultation_id)
JOIN appointments a USING (appointment_id)
JOIN doctors d USING (doctor_id)
JOIN departments dp USING (department_id);

INSERT INTO bill_items (bill_id, description, quantity, unit_price)
SELECT b.bill_id, m.name || ' ' || m.strength, pi.quantity, m.unit_price
FROM bills b
JOIN prescriptions p USING (consultation_id)
JOIN prescription_items pi USING (prescription_id)
JOIN medications m USING (medication_id);

-- Seed full, partial, and unpaid payments.
INSERT INTO payments (bill_id, received_by, amount, method, idempotency_key, paid_at)
SELECT bill_id, 2,
       CASE WHEN bill_id % 20 < 14 THEN total_amount ELSE round(total_amount / 2, 2) END,
       (ARRAY['cash','momo','card','insurance'])[bill_id % 4 + 1]::payment_method,
       md5('seed-' || bill_id)::uuid, issued_at + interval '1 hour'
FROM bills WHERE bill_id % 20 < 17 AND total_amount > 0;

UPDATE bills b SET amount_paid = p.paid
FROM (SELECT bill_id, sum(amount) AS paid FROM payments GROUP BY bill_id) p
WHERE p.bill_id = b.bill_id;

COMMIT;
ANALYZE;
