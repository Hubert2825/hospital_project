-- Hospital database schema

BEGIN;

CREATE EXTENSION IF NOT EXISTS btree_gist;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TYPE sex_type            AS ENUM ('male', 'female');
CREATE TYPE appointment_status  AS ENUM ('scheduled', 'completed', 'cancelled', 'no_show');
CREATE TYPE payment_method      AS ENUM ('cash', 'momo', 'card', 'insurance');
CREATE TYPE user_role           AS ENUM ('administrator', 'doctor', 'receptionist');

CREATE TABLE departments (
    department_id     int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name              text NOT NULL UNIQUE,
    consultation_fee  numeric(10,2) NOT NULL CHECK (consultation_fee >= 0)
);

CREATE TABLE doctors (
    doctor_id      int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    department_id  int NOT NULL REFERENCES departments,
    first_name     text NOT NULL,
    last_name      text NOT NULL,
    license_no     text NOT NULL UNIQUE,
    phone          text NOT NULL UNIQUE CHECK (phone ~ '^0[0-9]{9}$'),
    email          text NOT NULL UNIQUE
);

CREATE TABLE patients (
    patient_id     int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    national_id    text UNIQUE CHECK (national_id ~ '^GHA-[0-9]{9}-[0-9]$'),
    first_name     text NOT NULL,
    last_name      text NOT NULL,
    date_of_birth  date NOT NULL CHECK (date_of_birth <= CURRENT_DATE),
    sex            sex_type NOT NULL,
    phone          text NOT NULL CHECK (phone ~ '^0[0-9]{9}$'),
    address        text,
    registered_at  timestamptz NOT NULL DEFAULT now()
);
-- Prevent case-only duplicate registrations.
CREATE UNIQUE INDEX uq_patient_identity
    ON patients (lower(first_name), lower(last_name), date_of_birth, phone);

CREATE TABLE users (
    user_id        int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    email          text NOT NULL UNIQUE,
    password_hash  text NOT NULL,
    role           user_role NOT NULL,
    doctor_id      int UNIQUE REFERENCES doctors,
    CHECK ((role = 'doctor') = (doctor_id IS NOT NULL))
);

CREATE TABLE appointments (
    appointment_id  int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    patient_id      int NOT NULL REFERENCES patients,
    doctor_id       int NOT NULL REFERENCES doctors,
    starts_at       timestamptz NOT NULL,
    ends_at         timestamptz NOT NULL,
    status          appointment_status NOT NULL DEFAULT 'scheduled',
    reason          text,
    CHECK (ends_at > starts_at),
    CONSTRAINT no_doctor_overlap EXCLUDE USING gist
        (doctor_id WITH =, tstzrange(starts_at, ends_at) WITH &&)
        WHERE (status IN ('scheduled', 'completed')),
    CONSTRAINT no_patient_overlap EXCLUDE USING gist
        (patient_id WITH =, tstzrange(starts_at, ends_at) WITH &&)
        WHERE (status IN ('scheduled', 'completed'))
);

-- Link consultations to appointments.
CREATE TABLE consultations (
    consultation_id  int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    appointment_id   int NOT NULL UNIQUE REFERENCES appointments,
    consulted_at     timestamptz NOT NULL,
    diagnosis        text NOT NULL,
    notes            text
);

CREATE TABLE medications (
    medication_id  int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name           text NOT NULL,
    strength       text NOT NULL,
    unit_price     numeric(10,2) NOT NULL CHECK (unit_price >= 0),
    UNIQUE (name, strength)
);

CREATE TABLE prescriptions (
    prescription_id  int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    consultation_id  int NOT NULL UNIQUE REFERENCES consultations ON DELETE CASCADE,
    issued_at        timestamptz NOT NULL
);

CREATE TABLE prescription_items (
    prescription_id  int NOT NULL REFERENCES prescriptions ON DELETE CASCADE,
    medication_id    int NOT NULL REFERENCES medications,
    dosage           text NOT NULL,
    frequency        text NOT NULL,
    duration_days    int NOT NULL CHECK (duration_days > 0),
    quantity         int NOT NULL CHECK (quantity > 0),
    PRIMARY KEY (prescription_id, medication_id)
);

-- Payment updates lock and maintain these totals atomically.
CREATE TABLE bills (
    bill_id          int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    consultation_id  int NOT NULL UNIQUE REFERENCES consultations,
    issued_at        timestamptz NOT NULL,
    total_amount     numeric(12,2) NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
    amount_paid      numeric(12,2) NOT NULL DEFAULT 0 CHECK (amount_paid >= 0),
    balance          numeric(12,2) GENERATED ALWAYS AS (total_amount - amount_paid) STORED,
    CONSTRAINT no_overpayment CHECK (amount_paid <= total_amount)
);

CREATE TABLE bill_items (
    bill_item_id  int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    bill_id       int NOT NULL REFERENCES bills ON DELETE CASCADE,
    description   text NOT NULL,
    quantity      int NOT NULL CHECK (quantity > 0),
    unit_price    numeric(10,2) NOT NULL CHECK (unit_price >= 0)
);

CREATE TABLE payments (
    payment_id       int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    bill_id          int NOT NULL REFERENCES bills,
    received_by      int NOT NULL REFERENCES users,
    amount           numeric(12,2) NOT NULL CHECK (amount > 0),
    method           payment_method NOT NULL,
    idempotency_key  uuid NOT NULL UNIQUE,
    paid_at          timestamptz NOT NULL DEFAULT now()
);

-- Keep bill totals in sync with bill items.
CREATE FUNCTION sync_bill_total() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP IN ('UPDATE', 'DELETE') THEN
        UPDATE bills SET total_amount = total_amount - OLD.quantity * OLD.unit_price
        WHERE bill_id = OLD.bill_id;
    END IF;
    IF TG_OP IN ('INSERT', 'UPDATE') THEN
        UPDATE bills SET total_amount = total_amount + NEW.quantity * NEW.unit_price
        WHERE bill_id = NEW.bill_id;
    END IF;
    RETURN NULL;
END $$;

CREATE TRIGGER trg_bill_total
AFTER INSERT OR UPDATE OR DELETE ON bill_items
FOR EACH ROW EXECUTE FUNCTION sync_bill_total();

COMMIT;
