-- Test role permissions as a superuser.
SET ROLE hospital_receptionist;
-- Receptionist: patients allowed
SELECT patient_id, first_name, last_name FROM patients LIMIT 2;
-- Receptionist: diagnoses denied
SELECT diagnosis FROM consultations LIMIT 1;

SET ROLE hospital_doctor;
-- Doctor: clinical records allowed
SELECT consultation_id, diagnosis FROM consultations LIMIT 2;
-- Doctor: payments denied
SELECT * FROM payments LIMIT 1;
RESET ROLE;

-- Grant, then revoke
GRANT SELECT ON bills TO hospital_receptionist;
SET ROLE hospital_receptionist;
SELECT bill_id, balance FROM bills LIMIT 1;
RESET ROLE;
REVOKE SELECT ON bills FROM hospital_receptionist;
SET ROLE hospital_receptionist;
SELECT bill_id, balance FROM bills LIMIT 1;
RESET ROLE;
