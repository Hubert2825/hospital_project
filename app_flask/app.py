"""Hospital Management System (Flask). Run: flask --app app run"""
import os, secrets, uuid
from datetime import datetime, timedelta, timezone
from functools import wraps

import psycopg
from flask import Flask, abort, flash, redirect, render_template, request, session, url_for
from flask_wtf.csrf import CSRFProtect
from psycopg.rows import dict_row

app = Flask(__name__)
app.config["SECRET_KEY"] = os.getenv("SECRET_KEY") or secrets.token_hex(32)
app.config["SESSION_COOKIE_SAMESITE"] = "Lax"
CSRFProtect(app)
DSN = os.getenv("DATABASE_URL", "dbname=hospital user=postgres host=localhost")
ROLES = {"administrator": "hospital_admin", "doctor": "hospital_doctor",
         "receptionist": "hospital_receptionist"}
FRONT = [("patients", "Patients"), ("appointments", "Appointments")]
MENUS = {"receptionist": FRONT,
         "doctor": [("consultations", "Consultations"), ("records", "Records")],
         "administrator": FRONT + [("payments", "Payments"), ("reports", "Reports"), ("doctors", "Doctors")]}


def connect():
    conn = psycopg.connect(DSN, row_factory=dict_row, options="-c timezone=UTC")
    if "user" in session:  # limit this request to the signed-in role
        conn.execute(f"SET ROLE {ROLES[session['user']['role']]}")
    return conn


def query(sql, params=()):
    with connect() as conn:
        return conn.execute(sql, params).fetchall()


def options(sql, params=()):
    return [(r["id"], r["label"]) for r in query(sql, params)]


def field(name, label="", type="text", value="", choices=None, required=True):
    return dict(name=name, label=label, type=type, value=value, options=choices, required=required)


def page(title, forms=(), tables=(), search=None):
    role = session.get("user", {}).get("role")
    return render_template("page.html", title=title, forms=forms, tables=tables,
                           search=search, menu=MENUS.get(role, []))


def save(action, message):
    """Run action(conn) as one transaction, then redirect back (no double submit on refresh)."""
    try:
        with connect() as conn:
            action(conn)
        flash(message, "success")
    except psycopg.errors.ExclusionViolation:
        flash("That time clashes with another appointment.", "danger")
    except psycopg.errors.UniqueViolation:
        flash("That record already exists.", "danger")
    except (psycopg.Error, ValueError) as e:
        diag = getattr(e, "diag", None)
        flash(diag.message_primary if diag else str(e), "danger")
    return redirect(request.full_path)


def allow(view):
    @wraps(view)
    def wrapper():
        if "user" not in session:
            return redirect(url_for("login"))
        if view.__name__ not in dict(MENUS[session["user"]["role"]]):
            abort(403)
        return view()
    return wrapper


def matching_patients(term):
    if not term:
        return []
    like = f"%{term}%"
    return options("""SELECT patient_id AS id, first_name || ' ' || last_name || ' · ' || phone AS label
                      FROM patients WHERE first_name || ' ' || last_name ILIKE %s
                      OR phone LIKE %s OR national_id ILIKE %s ORDER BY label LIMIT 50""", (like, like, like))


@app.route("/", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        session.clear()
        found = query("""SELECT user_id, role::text, doctor_id FROM users
                         WHERE email=%s AND password_hash=crypt(%s, password_hash)""",
                      (request.form["email"].strip().lower(), request.form["password"]))
        if found:
            session["user"] = found[0]
        else:
            flash("Wrong email or password.", "danger")
    if "user" in session:
        return redirect(url_for(MENUS[session["user"]["role"]][0][0]))
    return page("Sign in", [dict(heading="", button="Sign in", fields=[
        field("email", "Email", "email"), field("password", "Password", "password")])])


@app.post("/logout")
def logout():
    session.clear()
    return redirect(url_for("login"))


@app.route("/patients", methods=["GET", "POST"])
@allow
def patients():
    if request.method == "POST":
        f = {k: v.strip() for k, v in request.form.items()}
        return save(lambda c: c.execute(
            """INSERT INTO patients (first_name,last_name,date_of_birth,sex,phone,national_id,address)
               VALUES (%s,%s,%s,%s,%s,%s,%s)""",
            (f["first"], f["last"], f["dob"], f["sex"], f["phone"], f["card"].upper() or None, f["address"])),
            "Patient registered.")
    term = request.args.get("q", "").strip()
    found = query("""SELECT first_name, last_name, date_of_birth, phone FROM patients
                     WHERE first_name || ' ' || last_name ILIKE %s OR phone LIKE %s OR national_id ILIKE %s
                     ORDER BY last_name LIMIT 50""", (f"%{term}%",) * 3) if term else []
    form = dict(heading="Register patient", button="Register", fields=[
        field("first", "First name"), field("last", "Last name"), field("dob", "Date of birth", "date"),
        field("sex", "Sex", choices=[("female", "Female"), ("male", "Male")]),
        field("phone", "Phone (10 digits)"), field("card", "Ghana Card (optional)", required=False),
        field("address", "Address", required=False)])
    return page("Patients", [form], [("Search results", found)] if term else [], term)


@app.route("/appointments", methods=["GET", "POST"])
@allow
def appointments():
    if request.method == "POST":
        f = request.form
        if "cancel" in f:
            return save(lambda c: c.execute(
                "UPDATE appointments SET status='cancelled' WHERE appointment_id=%s AND status='scheduled'",
                (f["cancel"],)), "Appointment cancelled.")

        def book(c):
            start = datetime.fromisoformat(f["start"]).replace(tzinfo=timezone.utc)
            if start < datetime.now(timezone.utc):
                raise ValueError("Choose a future time.")
            c.execute("""INSERT INTO appointments (patient_id,doctor_id,starts_at,ends_at,reason)
                         VALUES (%s,%s,%s,%s,%s)""",
                      (f["patient"], f["doctor"], start, start + timedelta(minutes=30), f["reason"]))
        return save(book, "Appointment booked.")
    term = request.args.get("q", "").strip()
    rows = query("""SELECT appointment_id, to_char(starts_at,'DD Mon HH24:MI') AS time,
                    p.first_name || ' ' || p.last_name AS patient,
                    d.first_name || ' ' || d.last_name AS doctor, status
                    FROM appointments a JOIN patients p USING (patient_id) JOIN doctors d USING (doctor_id)
                    WHERE starts_at >= current_date AND status='scheduled' ORDER BY starts_at LIMIT 50""")
    forms = []
    patients_found = matching_patients(term)
    if patients_found:
        doctors = options("""SELECT doctor_id AS id, first_name || ' ' || last_name || ' · ' || name AS label
                             FROM doctors JOIN departments USING (department_id) ORDER BY label""")
        forms.append(dict(heading="Book appointment", button="Book", fields=[
            field("patient", "Patient", choices=patients_found), field("doctor", "Doctor", choices=doctors),
            field("start", "Date and time", "datetime-local"), field("reason", "Reason", required=False)]))
    elif term:
        flash("No patient matches that search.", "warning")
    if rows:
        forms.append(dict(heading="Cancel appointment", button="Cancel it", fields=[field(
            "cancel", "Appointment",
            choices=[(r["appointment_id"], f"{r['time']} · {r['patient']}") for r in rows])]))
    return page("Appointments", forms, [("Upcoming", rows)], term)


@app.route("/consultations", methods=["GET", "POST"])
@allow
def consultations():
    doctor = session["user"]["doctor_id"]
    if request.method == "POST":
        f = request.form

        def record(c):
            done = c.execute("""INSERT INTO consultations (appointment_id,consulted_at,diagnosis,notes)
                                SELECT appointment_id, now(), %s, %s FROM appointments
                                WHERE appointment_id=%s AND doctor_id=%s AND status='scheduled'
                                AND starts_at::date <= current_date RETURNING consultation_id""",
                             (f["diagnosis"], f["notes"], f["appointment"], doctor)).fetchone()
            if not done:
                raise ValueError("That appointment is not available to you.")
            if f["medication"]:
                pid = c.execute("""INSERT INTO prescriptions (consultation_id,issued_at) VALUES (%s,now())
                                   RETURNING prescription_id""", (done["consultation_id"],)).fetchone()
                c.execute("INSERT INTO prescription_items VALUES (%s,%s,%s,%s,%s,%s)",
                          (pid["prescription_id"], f["medication"], f["dosage"], f["frequency"],
                           f["days"], f["quantity"]))
            c.execute("UPDATE appointments SET status='completed' WHERE appointment_id=%s", (f["appointment"],))
        return save(record, "Consultation saved.")
    due = options("""SELECT appointment_id AS id,
                     to_char(starts_at,'DD Mon HH24:MI') || ' · ' || first_name || ' ' || last_name AS label
                     FROM appointments JOIN patients USING (patient_id)
                     WHERE doctor_id=%s AND status='scheduled' AND starts_at::date <= current_date
                     ORDER BY starts_at DESC""", (doctor,))
    if not due:
        flash("No appointments are due.", "info")
        return page("Consultations")
    meds = options("SELECT medication_id AS id, name || ' ' || strength AS label FROM medications ORDER BY name")
    return page("Consultations", [dict(heading="Record consultation", button="Save", fields=[
        field("appointment", "Appointment", choices=due), field("diagnosis", "Diagnosis"),
        field("notes", "Notes", required=False),
        field("medication", "Medication", choices=[("", "No prescription")] + meds),
        field("dosage", "Dosage", value="1 tablet"), field("frequency", "Frequency", value="Three times daily"),
        field("days", "Days", "number", 5), field("quantity", "Quantity", "number", 15)])])


@app.route("/records")
@allow
def records():
    term = request.args.get("q", "").strip()
    tables = [(label, query("""SELECT consulted_at::date AS date, diagnosis, notes,
                               string_agg(m.name || ' ' || m.strength, ', ') AS prescribed
                               FROM consultations c JOIN appointments a USING (appointment_id)
                               LEFT JOIN prescriptions p USING (consultation_id)
                               LEFT JOIN prescription_items i USING (prescription_id)
                               LEFT JOIN medications m USING (medication_id)
                               WHERE a.patient_id=%s GROUP BY c.consultation_id ORDER BY consulted_at DESC""", (pid,)))
              for pid, label in matching_patients(term)[:5]]
    return page("Patient records", tables=tables, search=term)


@app.route("/payments", methods=["GET", "POST"])
@allow
def payments():
    if request.method == "POST":
        f = request.form
        return save(lambda c: c.execute(
            "SELECT record_payment(%s,%s::numeric,%s::payment_method,%s::uuid,%s)",
            (f["bill"], f["amount"], f["method"], f["key"], session["user"]["user_id"])), "Payment recorded.")
    term = request.args.get("q", "").strip()
    bills = []
    for pid, label in matching_patients(term)[:20]:
        bills += options("""SELECT bill_id AS id, %s || ' · bill ' || bill_id || ' · owes GH₵' || balance AS label
                            FROM bills JOIN consultations USING (consultation_id)
                            JOIN appointments USING (appointment_id)
                            WHERE patient_id=%s AND balance > 0 ORDER BY bill_id""", (label, pid))
    if term and not bills:
        flash("No outstanding bills match that search.", "info")
    form = dict(heading="Record payment", button="Pay", fields=[
        field("bill", "Bill", choices=bills), field("amount", "Amount (GH₵)", "number"),
        field("method", "Method", choices=[(m, m.title()) for m in ("cash", "momo", "card", "insurance")]),
        field("key", type="hidden", value=str(uuid.uuid4()))])  # blocks double charging
    return page("Payments", [form] if bills else [], search=term)


@app.route("/reports")
@allow
def reports():
    return page("Reports", tables=[
        ("Revenue by department", query(
            """SELECT dp.name AS department, sum(total_amount) AS billed, sum(amount_paid) AS collected
               FROM bills JOIN consultations USING (consultation_id) JOIN appointments USING (appointment_id)
               JOIN doctors USING (doctor_id) JOIN departments dp USING (department_id)
               GROUP BY dp.department_id ORDER BY billed DESC""")),
        ("Monthly revenue", query(
            "SELECT to_char(paid_at,'YYYY-MM') AS month, sum(amount) AS revenue FROM payments GROUP BY 1 ORDER BY 1")),
        ("Largest outstanding balances", query(
            """SELECT p.first_name || ' ' || p.last_name AS patient, p.phone, sum(balance) AS owed
               FROM bills JOIN consultations USING (consultation_id) JOIN appointments USING (appointment_id)
               JOIN patients p USING (patient_id) WHERE balance > 0
               GROUP BY p.patient_id ORDER BY owed DESC LIMIT 20"""))])


@app.route("/doctors", methods=["GET", "POST"])
@allow
def doctors():
    if request.method == "POST":
        f = request.form

        def add(c):
            if len(f["password"]) < 8:
                raise ValueError("Password needs at least 8 characters.")
            email = f["email"].strip().lower()
            did = c.execute("""INSERT INTO doctors (department_id,first_name,last_name,license_no,phone,email)
                               VALUES (%s,%s,%s,%s,%s,%s) RETURNING doctor_id""",
                            (f["dept"], f["first"], f["last"], f["license"], f["phone"], email)).fetchone()
            c.execute("""INSERT INTO users (email,password_hash,role,doctor_id)
                         VALUES (%s,crypt(%s,gen_salt('bf')),'doctor',%s)""", (email, f["password"], did["doctor_id"]))
        return save(add, "Doctor registered.")
    depts = options("SELECT department_id AS id, name AS label FROM departments ORDER BY name")
    return page("Doctors", [dict(heading="Register doctor", button="Register", fields=[
        field("dept", "Department", choices=depts), field("first", "First name"), field("last", "Last name"),
        field("license", "License number"), field("phone", "Phone"), field("email", "Email", "email"),
        field("password", "Temporary password", "password")])])
