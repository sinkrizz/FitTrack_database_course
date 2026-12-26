import secrets
from datetime import date, timedelta

import psycopg
from flask import Flask, redirect, render_template, request, session, url_for

import admin
import member
import trainer
from db import close_db, connect, current_user, logins

app = Flask(__name__)
app.secret_key = secrets.token_hex(32)
app.config["SESSION_COOKIE_SAMESITE"] = "Lax"
app.teardown_appcontext(close_db)

# One file per role
app.register_blueprint(member.pages)
app.register_blueprint(trainer.pages)
app.register_blueprint(admin.pages)

HOME_PAGES = {"admin": "admin.overview", "trainer": "trainer.my_classes",
              "member": "member.my_bookings"}

@app.route("/")
def home():
    user = current_user()
    if user is None:
        return redirect(url_for("login"))
    return redirect(url_for(HOME_PAGES[user["role"]]))

@app.route("/login", methods=["GET", "POST"])
def login():
    error = None
    if request.method == "POST":
        username = request.form["username"].strip()
        password = request.form["password"]
        try:
            # PostgreSQL itself checks the password
            with connect(username, password) as conn:
                row = conn.execute(
                    "SELECT full_name, role FROM users WHERE db_username = current_user"
                ).fetchone()
            if row:
                token = secrets.token_hex(16)
                logins[token] = {"username": username, "password": password,
                                 "name": row["full_name"], "role": row["role"]}
                session["token"] = token
                return redirect(url_for("home"))
            error = "This account has no FitTrack profile."
        except psycopg.errors.InsufficientPrivilege:
            error = "This account has no FitTrack profile."
        except psycopg.OperationalError as e:
            print(e)
            error = "Could not log in. Check your username and password."
    return render_template("login.html", error=error)

@app.route("/logout", methods=["POST"])
def logout():
    logins.pop(session.get("token"), None)
    session.clear()
    return redirect(url_for("login"))

# ---------- Problems ----------

@app.errorhandler(404)
def not_found(e):
    return render_template("error.html", title="Page not found",
                           text="This page does not exist."), 404

@app.errorhandler(psycopg.OperationalError)
def no_database(e):
    print(e)
    return render_template("error.html", title="No connection to the database",
                           text="Check that PostgreSQL is running, then reload the page."), 503

@app.errorhandler(psycopg.errors.UndefinedTable)
def not_installed(e):
    print(e)
    return render_template("error.html", title="One step is missing",
                           text="Run website.sql in pgAdmin on the fit_track database, "
                                "then reload the page."), 500

# ---------- Things every template can use ----------

@app.context_processor
def add_user():
    return {"user": current_user()}

@app.template_filter("day")
def day(value):
    d = value if type(value) is date else value.date()
    if d == date.today():
        return "Today"
    if d == date.today() + timedelta(days=1):
        return "Tomorrow"
    return d.strftime("%A")

@app.template_filter("date")
def full_date(value):
    return f"{value.day} {value.strftime('%b %Y')}"

@app.template_filter("time")
def time(value):
    return value.strftime("%H:%M")

@app.template_filter("money")
def money(value):
    return f"{value:,.0f} som"

if __name__ == "__main__":
    app.run(debug=True)
