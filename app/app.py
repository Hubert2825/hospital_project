"""Hospital Management System. Run: streamlit run app.py"""
import os
import uuid
from datetime import date, datetime, time, timedelta, timezone

import psycopg
import streamlit as st
from psycopg.rows import dict_row

DSN = os.getenv("DATABASE_URL", "dbname=hospital user=postgres host=localhost")
ROLES = {"administrator": "hospital_admin", "doctor": "hospital_doctor",
         "receptionist": "hospital_receptionist"}


def connect():
    conn = psycopg.connect(DSN, row_factory=dict_row, options="-c timezone=UTC")
    user = st.session_state.get("user")
    if user:  # every query after login runs with that role's permissions only
        conn.execute(f"SET ROLE {ROLES[user['role']]}")
    return conn


def query(sql, params=()):
    with connect() as conn:
        return conn.execute(sql, params).fetchall()


def run(action, success):
    """Run action(conn) as one transaction and report the outcome."""
    try:
        with connect() as conn:
            action(conn)
    except psycopg.errors.ExclusionViolation:
        st.error("That time clashes with another appointment.")
    except psycopg.errors.UniqueViolation:
        st.error("That record already exists.")
    except psycopg.Error as e:
        st.error(e.diag.message_primary or "Database error")
    else:
        st.success(success)
        return True
    return False


def table(rows):
    if rows:
        st.dataframe(rows, hide_index=True)
    else:
        st.info("No records found.")


def pick(label, rows, key, name):
    if not rows:
        st.info(f"No {label.lower()} found.")
        return None
    names = {r[key]: r[name] for r in rows}
    return st.selectbox(label, list(names), format_func=names.get)


def find_patient():
    term = st.text_input("Search patient by name, phone or Ghana Card").strip()
    if not term:
        return None
    like = f"%{term}%"
    rows = query("""SELECT patient_id, first_name || ' ' || last_name || ' · ' || phone AS label
                    FROM patients
                    WHERE first_name || ' ' || last_name ILIKE %s OR phone LIKE %s OR national_id ILIKE %s
                    ORDER BY last_name, first_name LIMIT 50""", (like, like, like))
    return pick("Patient", rows, "patient_id", "label")


def register_patient():
    with st.form("patient", clear_on_submit=False):
        first = st.text_input("First name").strip()
        last = st.text_input("Last name").strip()
        dob = st.date_input("Date of birth", value=None, min_value=date(1900, 1, 1), max_value=date.today())
        sex = st.selectbox("Sex", ["female", "male"])
        phone = st.text_input("Phone (10 digits)").strip()
        card = st.text_input("Ghana Card (GHA-000000000-0, optional)").strip().upper()
        address = st.text_input("Address").strip()
        if st.form_submit_button("Register patient"):
            if not (first and last and dob and phone):
                st.error("Name, date of birth and phone are required.")
            else:
                run(lambda c: c.execute(
                    """INSERT INTO patients (first_name,last_name,date_of_birth,sex,phone,national_id,address)
                       VALUES (%s,%s,%s,%s,%s,%s,%s)""",
                    (first, last, dob, sex, phone, card or None, address or None)), "Patient registered.")


def appointments():
    st.subheader("Book")
    patient = find_patient()
    doctors = query("""SELECT doctor_id, first_name || ' ' || last_name || ' · ' || name AS label
                       FROM doctors JOIN departments USING (department_id) ORDER BY label""")
    doctor = pick("Doctor", doctors, "doctor_id", "label")
    day = st.date_input("Date", min_value=date.today())
    at = st.time_input("Time", value=time(9, 0), step=1800)
    reason = st.text_input("Reason")
    if st.button("Book appointment", disabled=not patient):
        start = datetime.combine(day, at, tzinfo=timezone.utc)
        run(lambda c: c.execute(
            "INSERT INTO appointments (patient_id,doctor_id,starts_at,ends_at,reason) VALUES (%s,%s,%s,%s,%s)",
            (patient, doctor, start, start + timedelta(minutes=30), reason)), "Appointment booked.")

    st.subheader("Appointments on this date")
    rows = query("""SELECT appointment_id, to_char(starts_at,'HH24:MI') AS time,
                    p.first_name || ' ' || p.last_name AS patient,
                    d.first_name || ' ' || d.last_name AS doctor, status
                    FROM appointments a JOIN patients p USING (patient_id) JOIN doctors d USING (doctor_id)
                    WHERE starts_at::date = %s ORDER BY starts_at""", (day,))
    table(rows)
    open_ids = [r["appointment_id"] for r in rows if r["status"] == "scheduled"]
    if open_ids:
        chosen = st.selectbox("Appointment to cancel", open_ids)
        if st.button("Cancel appointment"):
            run(lambda c: c.execute("UPDATE appointments SET status='cancelled' WHERE appointment_id=%s",
                                    (chosen,)), "Appointment cancelled.")


def consultations():
    doctor = st.session_state.user["doctor_id"]
    day = st.date_input("Date", max_value=date.today())
    rows = query("""SELECT appointment_id, to_char(starts_at,'HH24:MI') || ' · ' || first_name || ' ' || last_name AS label
                    FROM appointments JOIN patients USING (patient_id)
                    WHERE doctor_id=%s AND starts_at::date=%s AND status='scheduled' ORDER BY starts_at""",
                 (doctor, day))
    appt = pick("Scheduled appointment", rows, "appointment_id", "label")
    if not appt:
        return
    meds = query("SELECT medication_id, name || ' ' || strength AS label FROM medications ORDER BY name")
    names = {m["medication_id"]: m["label"] for m in meds}
    with st.form("consult"):
        diagnosis = st.text_input("Diagnosis").strip()
        notes = st.text_area("Notes")
        med = st.selectbox("Medication", [None, *names], format_func=lambda m: names.get(m, "No prescription"))
        dosage = st.text_input("Dosage", "1 tablet")
        frequency = st.text_input("Frequency", "Three times daily")
        days = st.number_input("Days", 1, 90, 5)
        quantity = st.number_input("Quantity", 1, 500, 15)
        submitted = st.form_submit_button("Save consultation")
    if submitted and not diagnosis:
        st.error("Enter a diagnosis.")
    elif submitted:
        def save(c):
            cid = c.execute("""INSERT INTO consultations (appointment_id,consulted_at,diagnosis,notes)
                               VALUES (%s,now(),%s,%s) RETURNING consultation_id""",
                            (appt, diagnosis, notes)).fetchone()["consultation_id"]
            if med:
                pid = c.execute("""INSERT INTO prescriptions (consultation_id,issued_at)
                                   VALUES (%s,now()) RETURNING prescription_id""", (cid,)).fetchone()["prescription_id"]
                c.execute("INSERT INTO prescription_items VALUES (%s,%s,%s,%s,%s,%s)",
                          (pid, med, dosage, frequency, days, quantity))
            c.execute("UPDATE appointments SET status='completed' WHERE appointment_id=%s", (appt,))
        run(save, "Consultation saved.")


def records():
    patient = find_patient()
    if patient:
        table(query("""SELECT consulted_at::date AS date, diagnosis, notes,
                       string_agg(m.name || ' ' || m.strength, ', ') AS prescribed
                       FROM consultations c JOIN appointments a USING (appointment_id)
                       LEFT JOIN prescriptions p USING (consultation_id)
                       LEFT JOIN prescription_items i USING (prescription_id)
                       LEFT JOIN medications m USING (medication_id)
                       WHERE a.patient_id=%s GROUP BY c.consultation_id ORDER BY consulted_at DESC""", (patient,)))


def payments():
    patient = find_patient()
    if not patient:
        return
    bills = query("""SELECT bill_id, 'Bill ' || bill_id || ' · owes GH₵' || balance AS label
                     FROM bills JOIN consultations USING (consultation_id)
                     JOIN appointments USING (appointment_id)
                     WHERE patient_id=%s AND balance > 0 ORDER BY bill_id""", (patient,))
    bill = pick("Outstanding bill", bills, "bill_id", "label")
    if not bill:
        return
    amount = st.number_input("Amount (GH₵)", min_value=0.01, value=None, format="%.2f")
    method = st.selectbox("Method", ["cash", "momo", "card", "insurance"])
    key = st.session_state.setdefault(f"key_{bill}", str(uuid.uuid4()))  # blocks double clicks
    if st.button("Record payment", disabled=amount is None):
        if run(lambda c: c.execute("SELECT record_payment(%s,%s::numeric,%s::payment_method,%s::uuid,%s)",
                                   (bill, str(amount), method, key, st.session_state.user["user_id"])),
               "Payment recorded."):
            del st.session_state[f"key_{bill}"]


def register_doctor():
    depts = query("SELECT department_id, name FROM departments ORDER BY name")
    with st.form("doctor"):
        dept = pick("Department", depts, "department_id", "name")
        f = {k: st.text_input(k).strip() for k in
             ("First name", "Last name", "License number", "Phone", "Email")}
        password = st.text_input("Temporary password", type="password")
        if st.form_submit_button("Register doctor"):
            if not all(f.values()) or len(password) < 8:
                st.error("Fill every field. Password needs at least 8 characters.")
            else:
                def save(c):
                    did = c.execute("""INSERT INTO doctors (department_id,first_name,last_name,license_no,phone,email)
                                       VALUES (%s,%s,%s,%s,%s,%s) RETURNING doctor_id""",
                                    (dept, *f.values())).fetchone()["doctor_id"]
                    c.execute("""INSERT INTO users (email,password_hash,role,doctor_id)
                                 VALUES (%s,crypt(%s,gen_salt('bf')),'doctor',%s)""", (f["Email"], password, did))
                run(save, "Doctor registered.")


def reports():
    st.subheader("Revenue by department")
    table(query("""SELECT dp.name AS department, sum(total_amount) AS billed, sum(amount_paid) AS collected
                   FROM bills JOIN consultations USING (consultation_id) JOIN appointments USING (appointment_id)
                   JOIN doctors USING (doctor_id) JOIN departments dp USING (department_id)
                   GROUP BY dp.department_id ORDER BY billed DESC"""))
    st.subheader("Monthly revenue")
    table(query("""SELECT to_char(paid_at,'YYYY-MM') AS month, sum(amount) AS revenue
                   FROM payments GROUP BY 1 ORDER BY 1"""))
    st.subheader("Largest outstanding balances")
    table(query("""SELECT p.first_name || ' ' || p.last_name AS patient, p.phone, sum(balance) AS owed
                   FROM bills JOIN consultations USING (consultation_id) JOIN appointments USING (appointment_id)
                   JOIN patients p USING (patient_id) WHERE balance > 0
                   GROUP BY p.patient_id ORDER BY owed DESC LIMIT 20"""))


PAGES = {
    "receptionist": {"Register patient": register_patient, "Appointments": appointments},
    "doctor": {"Consultations": consultations, "Patient records": records},
    "administrator": {"Payments": payments, "Reports": reports, "Register doctor": register_doctor,
                      "Register patient": register_patient, "Appointments": appointments},
}

st.set_page_config(page_title="Hospital Management", page_icon="🏥")
if "user" not in st.session_state:
    st.title("Hospital sign in")
    with st.form("login"):
        email = st.text_input("Email").strip().lower()
        password = st.text_input("Password", type="password")
        if st.form_submit_button("Sign in"):
            found = query("""SELECT user_id, email, role::text, doctor_id FROM users
                             WHERE email=%s AND password_hash = crypt(%s, password_hash)""", (email, password))
            if found:
                st.session_state.user = found[0]
                st.rerun()
            st.error("Wrong email or password.")
else:
    user = st.session_state.user
    st.sidebar.write(f"{user['email']} ({user['role']})")
    page = st.sidebar.radio("Menu", list(PAGES[user["role"]]))
    if st.sidebar.button("Sign out"):
        st.session_state.clear()
        st.rerun()
    st.title(page)
    PAGES[user["role"]][page]()
