-- Create hospital roles and grants.
DO $$
DECLARE r text;
BEGIN
    FOREACH r IN ARRAY ARRAY['hospital_admin','hospital_doctor','hospital_receptionist'] LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
            EXECUTE format('CREATE ROLE %I NOLOGIN', r);
        END IF;
    END LOOP;
    -- Create demo logins.
    FOREACH r IN ARRAY ARRAY['admin','doctor','receptionist'] LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r || '_user') THEN
            EXECUTE format('CREATE ROLE %I LOGIN PASSWORD %L IN ROLE %I',
                           r || '_user', 'ChangeMe!2026', 'hospital_' || r);
        END IF;
    END LOOP;
END $$;

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION record_payment FROM PUBLIC;

-- Administrator access
GRANT ALL ON ALL TABLES IN SCHEMA public TO hospital_admin;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO hospital_admin;
GRANT EXECUTE ON FUNCTION record_payment TO hospital_admin;

-- Doctor access
GRANT SELECT ON departments, doctors, patients, appointments, medications TO hospital_doctor;
GRANT UPDATE (status) ON appointments TO hospital_doctor;
GRANT SELECT, INSERT, UPDATE ON consultations, prescriptions, prescription_items TO hospital_doctor;

-- Receptionist access
GRANT SELECT ON departments, doctors TO hospital_receptionist;
GRANT SELECT, INSERT, UPDATE ON patients, appointments TO hospital_receptionist;
