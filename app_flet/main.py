"""Flet trial: sign in, register patients, book appointments. Run: flet run main.py"""
import os
from datetime import date, datetime, timedelta, timezone

import flet as ft
import psycopg

DSN = os.getenv("DATABASE_URL", "dbname=hospital user=postgres host=localhost")
# This trial covers the receptionist screens (administrators may use them too)
ROLES = {"receptionist": "hospital_receptionist", "administrator": "hospital_admin"}


def query(sql, params=(), role=None):
    """Run one statement as one transaction under the given database role."""
    with psycopg.connect(DSN, options="-c timezone=UTC") as conn:
        if role:
            conn.execute(f"SET ROLE {role}")
        cur = conn.execute(sql, params)
        return cur.fetchall() if cur.description else []


def main(page: ft.Page):
    page.title = "Hospital Management"
    page.scroll = ft.ScrollMode.AUTO
    session = {}

    def notify(text):
        page.show_dialog(ft.SnackBar(ft.Text(text)))

    def safe(sql, params=()):
        """Return rows, or None after showing what went wrong."""
        try:
            return query(sql, params, session.get("role"))
        except psycopg.errors.ExclusionViolation:
            notify("That time clashes with another appointment.")
        except psycopg.errors.UniqueViolation:
            notify("That patient is already registered.")
        except psycopg.errors.CheckViolation:
            notify("Check the phone number, Ghana Card and date of birth.")
        except psycopg.Error as e:
            notify(e.diag.message_primary or "Cannot connect to the database.")

    email = ft.TextField(label="Email")
    password = ft.TextField(label="Password", password=True, can_reveal_password=True)

    def sign_in(e):
        rows = safe("SELECT role::text FROM users WHERE email=%s AND password_hash=crypt(%s,password_hash)",
                    ((email.value or "").strip().lower(), password.value or ""))
        if rows is None:
            return
        if not rows or rows[0][0] not in ROLES:
            notify("Wrong email or password, or not a receptionist or administrator.")
            return
        session["role"] = ROLES[rows[0][0]]
        show_reception()

    def sign_out(e):
        session.clear()
        password.value = ""
        show_login()

    def show_login():
        page.clean()
        page.add(ft.Text("Hospital sign in", size=26), email, password,
                 ft.Button("Sign in", on_click=sign_in))

    def show_reception():
        first, last = ft.TextField(label="First name"), ft.TextField(label="Last name")
        dob = ft.TextField(label="Date of birth (YYYY-MM-DD)")
        sex = ft.Dropdown(label="Sex", value="female",
                          options=[ft.DropdownOption(key=s, text=s) for s in ("female", "male")])
        phone = ft.TextField(label="Phone (10 digits)")
        card = ft.TextField(label="Ghana Card (optional)")

        def register(e):
            values = [(f.value or "").strip() for f in (first, last, dob, phone)]
            if not all(values):
                notify("Name, date of birth and phone are required.")
                return
            try:
                born = date.fromisoformat(values[2])
            except ValueError:
                notify("Use YYYY-MM-DD for the date of birth.")
                return
            done = safe("""INSERT INTO patients (first_name,last_name,date_of_birth,sex,phone,national_id)
                           VALUES (%s,%s,%s,%s,%s,%s)""",
                        (values[0], values[1], born, sex.value, values[3],
                         (card.value or "").strip().upper() or None))
            if done is not None:
                for field in (first, last, dob, phone, card):
                    field.value = ""
                notify("Patient registered.")
                page.update()

        search = ft.TextField(label="Patient phone number")
        doctors = safe("""SELECT doctor_id, first_name || ' ' || last_name || ' · ' || name
                          FROM doctors JOIN departments USING (department_id) ORDER BY 2""") or []
        doctor = ft.Dropdown(label="Doctor",
                             options=[ft.DropdownOption(key=str(i), text=t) for i, t in doctors])
        when = ft.TextField(label="Date and time (YYYY-MM-DD HH:MM)")

        def book(e):
            found = safe("SELECT patient_id, first_name || ' ' || last_name FROM patients WHERE phone=%s",
                         ((search.value or "").strip(),))
            if found is None:
                return
            if len(found) != 1:
                notify("No patient has that number." if not found else "Several patients share that number.")
                return
            try:
                start = datetime.strptime((when.value or "").strip(), "%Y-%m-%d %H:%M").replace(tzinfo=timezone.utc)
            except ValueError:
                notify("Use YYYY-MM-DD HH:MM for the appointment.")
                return
            if not doctor.value or start < datetime.now(timezone.utc):
                notify("Choose a doctor and a future time.")
                return
            done = safe("INSERT INTO appointments (patient_id,doctor_id,starts_at,ends_at) VALUES (%s,%s,%s,%s)",
                        (found[0][0], int(doctor.value), start, start + timedelta(minutes=30)))
            if done is not None:
                notify(f"Booked for {found[0][1]}.")

        page.clean()
        page.add(ft.Text("Register patient", size=22), first, last, dob, sex, phone, card,
                 ft.Button("Register", on_click=register),
                 ft.Divider(),
                 ft.Text("Book appointment", size=22), search, doctor, when,
                 ft.Button("Book", on_click=book),
                 ft.TextButton("Sign out", on_click=sign_out))

    show_login()


if __name__ == "__main__":
    ft.run(main)
