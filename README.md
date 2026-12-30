# Hospital Management System

A PostgreSQL-based hospital management project for CPEN 211 that combines a normalized clinical database, role-based access control, transactional billing, query analysis, and a browser-based management interface.

The project demonstrates:

- Patient, doctor, appointment, consultation, prescription, medication, billing, and payment workflows
- PostgreSQL constraints, exclusion constraints, triggers, functions, and enums
- Appointment and payment transactions
- Idempotent, overpayment-safe payment processing
- Administrator, doctor, and receptionist database roles
- Query tuning with indexes and `EXPLAIN (ANALYZE, BUFFERS)`
- Database backup and restore procedures
- Flask and Streamlit applications, plus a small Flet prototype

![Entity relationship diagram](erd-diagram.png)

## Features

### Clinical and operational records

- Register and search patients by name, phone number, or Ghana Card number
- Organize doctors by department
- Schedule and cancel appointments
- Prevent overlapping scheduled or completed appointments for both doctors and patients
- Record consultations, diagnoses, and clinical notes
- Issue prescriptions with medication, dosage, frequency, duration, and quantity
- Create and update bills for consultation and medication charges

### Billing and payments

- Generate consultation and medication bill items through database triggers
- Store billed, paid, and calculated balance amounts
- Process payments through the `record_payment()` PostgreSQL function
- Prevent overpayments and negative balances
- Reject reused payment keys when the key, amount, or bill differs
- Allow repeated payment requests with the same idempotency key to return the original payment
- Lock a bill during payment processing to preserve atomicity

### Role-based access

The application uses separate PostgreSQL roles for each hospital user role:

| Application role | PostgreSQL role | Typical permissions |
|---|---|---|
| Administrator | `hospital_admin` | Manage database records, doctors, payments, and reports |
| Doctor | `hospital_doctor` | View clinical data, update appointments, and enter consultations and prescriptions |
| Receptionist | `hospital_receptionist` | Register patients and manage appointments |

The application signs into PostgreSQL as the configured database user, verifies credentials in the `users` table, and then issues `SET ROLE` for the signed-in role.

### User interfaces

The recommended interface is Flask.

- **Flask**: Full browser interface with role-specific navigation, CSRF protection, flash messages, patient search, appointments, consultations, records, payments, reports, and doctor registration
- **Streamlit**: Alternate full application interface with similar workflows
- **Flet**: Lightweight receptionist/administrator prototype for patient registration and appointment booking

## Project structure

| Path | Purpose |
|---|---|
| [01_schema.sql](01_schema.sql) | Database types, tables, constraints, and bill-total trigger |
| [02_seed.sql](02_seed.sql) | Departments, 40 doctors, 20,000 patients, appointments, consultations, and billing demo data |
| [03_queries.sql](03_queries.sql) | Reporting and operational SQL examples |
| [04_indexing.sql](04_indexing.sql) | Before/after index comparison using `EXPLAIN (ANALYZE, BUFFERS)` |
| [04_perf_queries.sql](04_perf_queries.sql) | Warm-up and execution-plan queries |
| [05_payment.sql](05_payment.sql) | Atomic `record_payment()` function |
| [06_transaction_demo.sql](06_transaction_demo.sql) | Commit, idempotency, rollback, and atomicity demonstrations |
| [07a_setup.sql](07a_setup.sql) | Test bill setup for transaction-lock demonstrations |
| [07b_user_a.sql](07b_user_a.sql) | User A transaction in the two-user locking test |
| [07c_user_b.sql](07c_user_b.sql) | User B transaction in the two-user locking test |
| [08_security.sql](08_security.sql) | Role creation and table/function grants |
| [09_security_demo.sql](09_security_demo.sql) | Demonstration of role permissions and grant/revoke behavior |
| [10_backup_restore.txt](10_backup_restore.txt) | PostgreSQL dump, restore, and verification commands |
| [11_app.sql](app/11_app.sql) | Optional consultation-trigger logic that creates consultation and medication bill items |
| [roles.sql](roles.sql) | Example cluster-level role dump |
| [hospital.dump](hospital.dump) | PostgreSQL custom-format database backup |
| [app_flask/](app_flask/) | Flask application |
| [app/](app/) | Streamlit application and automatic-billing SQL |
| [app_flet/](app_flet/) | Flet receptionist prototype |
| [screenshots/](screenshots/) | Project evidence, query results, and performance screenshots |
| [erd-diagram.png](erd-diagram.png) | Entity relationship diagram |

## Requirements

- PostgreSQL 14 or newer
- PostgreSQL command-line tools: `psql`, `createdb`, `pg_dump`, and `pg_restore`
- Python 3.10 or newer
- Windows PowerShell for the supplied commands

The Python applications require `psycopg` and one of the supported UI frameworks:

| Interface | Packages |
|---|---|
| Flask | `flask`, `flask-wtf`, `psycopg[binary]` |
| Streamlit | `streamlit`, `psycopg[binary]` |
| Flet | `flet[all]`, `psycopg[binary]` |

## Database setup

Open PowerShell in the project directory.

### 1. Create the database

```powershell
createdb hospital
```

If a database named `hospital` already exists, drop it only if you no longer need its data:

```powershell
dropdb --if-exists hospital
createdb hospital
```

Set the PostgreSQL password for the current shell if required:

```powershell
$env:PGPASSWORD = "YOUR_POSTGRES_PASSWORD"
```

### 2. Apply the schema

```powershell
psql -d hospital -f 01_schema.sql
```

The schema creates the `btree_gist` and `pgcrypto` extensions, enums, tables, constraints, and the bill-total trigger.

### 3. Load demo data

```powershell
psql -d hospital -f 02_seed.sql
```

The seed script uses a reference date of 2026-12-28 and creates deterministic demo records. Loading it again into an existing database will normally fail on unique constraints, so use a fresh database for repeated setup.

### 4. Install payment and application logic

```powershell
psql -d hospital -f 05_payment.sql
psql -d hospital -f app\11_app.sql
```

The consultation and medication triggers in `app\11_app.sql` create bill entries automatically.

### 5. Configure database roles

```powershell
psql -d hospital -f 08_security.sql
```

The role setup creates:

- `hospital_admin`
- `hospital_doctor`
- `hospital_receptionist`
- `admin_user`
- `doctor_user`
- `receptionist_user`

The demo login passwords from `08_security.sql` are `ChangeMe!2026`.

Change all demo passwords before using this project outside an isolated training environment.

### 6. Add optional demo and performance data

```powershell
psql -d hospital -f 03_queries.sql
psql -d hospital -f 04_indexing.sql
psql -d hospital -f 06_transaction_demo.sql
psql -d hospital -f 09_security_demo.sql
```

`06_transaction_demo.sql` intentionally demonstrates a failed and rolled-back transaction. Its output is evidence for transaction behavior, not an application error.

## Running the applications

### Flask

```powershell
cd app_flask
py -m venv .venv
.\.venv\Scripts\Activate.ps1
py -m pip install --upgrade pip
py -m pip install -r requirements.txt
$env:PGPASSWORD = "YOUR_POSTGRES_PASSWORD"
$env:DATABASE_URL = "dbname=hospital user=postgres host=localhost"
py -m flask --app app run --debug
```

Open `http://127.0.0.1:5000`.

Set a persistent Flask secret key in production or shared environments:

```powershell
$env:SECRET_KEY = "replace-with-a-long-random-secret"
```

Flask uses CSRF protection and stores the signed-in user in a Flask session.

### Streamlit

From the project directory:

```powershell
py -m pip install streamlit "psycopg[binary]>=3.2"
$env:PGPASSWORD = "YOUR_POSTGRES_PASSWORD"
$env:DATABASE_URL = "dbname=hospital user=postgres host=localhost"
py -m streamlit run app\app.py
```

Open the local URL printed by Streamlit, typically `http://localhost:8501`.

### Flet prototype

```powershell
cd app_flet
py -m venv .venv
.\.venv\Scripts\Activate.ps1
py -m pip install --upgrade pip
py -m pip install -r requirements.txt
$env:PGPASSWORD = "YOUR_POSTGRES_PASSWORD"
$env:DATABASE_URL = "dbname=hospital user=postgres host=localhost"
py main.py
```

The Flet interface currently demonstrates receptionist and administrator patient/appointment workflows. Doctor and payment screens are not part of this prototype.

## Demo accounts

These application accounts are created by `02_seed.sql`:

| Role | Email | Password |
|---|---|---|
| Administrator | `admin@hospital.example` | `ChangeMe!2026` |
| Receptionist | `reception@hospital.example` | `ChangeMe!2026` |
| Doctor | `doctor1@hospital.example` through `doctor40@hospital.example` | `ChangeMe!2026` |

Doctor accounts are linked to the corresponding `doctor_id` by the seed script.

> The credentials are demo-only. Replace them, rotate PostgreSQL passwords, and never commit production credentials or secrets.

## Main database entities

- `departments`: Hospital departments and consultation fees
- `doctors`: Doctors linked to departments and optional application users
- `patients`: Demographic and contact information
- `users`: Application credentials and assigned administrator, doctor, or receptionist role
- `appointments`: Scheduled time slots and status
- `consultations`: Diagnosis and notes linked to completed appointments
- `medications`: Medication catalog and unit prices
- `prescriptions`: Prescriptions linked to consultations
- `prescription_items`: Medication quantities and instructions
- `bills`: Consultation billing totals and balance
- `bill_items`: Individual consultation and medication charges
- `payments`: Recorded payment transactions

### Important integrity rules

- Doctors and patients cannot have overlapping scheduled or completed appointments
- A patient can have only one prescription tied to a consultation
- Bills use a generated stored balance: `total_amount - amount_paid`
- Payments cannot exceed the remaining bill balance
- Duplicate payment keys are detected by a unique constraint
- Bill totals change atomically when bill items are inserted, updated, or deleted
- The `record_payment()` function revalidates payment amounts and locks the bill before payment

## Running demonstrations

### Query examples

Run the report and operational queries:

```powershell
psql -d hospital -f 03_queries.sql
```

Examples include appointment history, busiest doctors, revenue by department, outstanding bills, repeat patients, running monthly revenue, and ranked doctors.

### Performance comparison

```powershell
psql -d hospital -f 04_indexing.sql
psql -d hospital -f 04_perf_queries.sql
```

The index script creates and compares indexes for:

- Patient appointment history
- Doctor schedules
- Payments by bill
- Patient lookup by phone

It also demonstrates dropping an index that did not improve the relevant aggregate query.

### Transaction and concurrency test

Prepare the test bill:

```powershell
psql -d hospital -f 07a_setup.sql
```

Open two separate `psql` sessions as the `postgres` or otherwise privileged database role.

In the first session:

```powershell
psql -d hospital -f 07b_user_a.sql
```

Immediately run this in the second session:

```powershell
psql -d hospital -f 07c_user_b.sql
```

User A locks and pays the prepared bill first. User B waits until the lock is released and should then be rejected if no remaining balance is available.

The shorter idempotency and rollback scenarios are available with:

```powershell
psql -d hospital -f 06_transaction_demo.sql
```

### Role security test

```powershell
psql -d hospital -f 09_security_demo.sql
```

This demonstrates that receptionists can access patient and appointment data but not consultations or payments, while doctors can access clinical records but not payment data.

## Backup and restore

Create a role-only dump:

```powershell
pg_dumpall --roles-only -f roles.sql
```

Create a custom-format database dump:

```powershell
pg_dump -Fc -d hospital -f hospital.dump
```

Restore into a new database:

```powershell
createdb hospital_restore
pg_restore --exit-on-error -d hospital_restore hospital.dump
```

Verify the source and restored databases:

```powershell
psql -d hospital -c "SELECT count(*), sum(balance) FROM bills"
psql -d hospital_restore -c "SELECT count(*), sum(balance) FROM bills"
```

The counts and balances should match. Use the custom-format backup for point-in-time-independent database restore during development and testing.

## Troubleshooting

### `createdb` or `psql` cannot connect

- Verify that the PostgreSQL service is running.
- Set `PGHOST`, `PGPORT`, `PGUSER`, and `PGPASSWORD` or pass an explicit connection URL.
- Verify that the `postgres` account is valid in your local installation.
- Confirm that Windows firewalls or local security software permit local PostgreSQL connections.

### Python cannot import `psycopg`

Install the binary package in the active environment:

```powershell
py -m pip install "psycopg[binary]>=3.2"
```

### Flask cannot connect to PostgreSQL

Check `DATABASE_URL` and `PGPASSWORD`:

```powershell
echo $env:DATABASE_URL
echo $env:PGPASSWORD
```

The default application DSN is:

```text
dbname=hospital user=postgres host=localhost
```

### Duplicate or missing database objects

For a clean training setup, recreate the database and rerun the SQL files in numbered order:

```powershell
dropdb --if-exists hospital
createdb hospital
psql -d hospital -f 01_schema.sql
psql -d hospital -f 02_seed.sql
psql -d hospital -f 05_payment.sql
psql -d hospital -f app\11_app.sql
psql -d hospital -f 08_security.sql
```

Do not recreate the database when it contains records you need to preserve.

### An appointment is rejected

The exclusion constraints reject overlapping time ranges for doctors or patients. Change the start time or cancel the conflicting appointment.

### A payment is rejected

Payment amounts must be positive, have no more than two decimal places, and not exceed the bill balance. A reused idempotency key may not be assigned to a different bill or amount.

## Security notes

- Demo role passwords are not suitable for production
- Passwords in `users` are stored as PostgreSQL `crypt()` hashes generated with bcrypt
- Flask and Streamlit run database operations under a role selected from the signed-in application user
- Flask includes CSRF protection for form submissions
- The Flet prototype is for demonstration and does not implement the complete security model
- The project should not be exposed to the public internet without HTTPS, hardened secrets, stronger session configuration, backups, audit logging, and formal authentication review
