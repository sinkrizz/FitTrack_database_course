"""Everything that talks to PostgreSQL, shared by all pages."""
import psycopg
from psycopg.rows import dict_row
from flask import flash, g, redirect, render_template, session, url_for

# Logged-in users, kept on the server so passwords never go into the browser cookie
logins = {}

def connect(username, password):
    return psycopg.connect(host="localhost", dbname="fit_track",
                           user=username, password=password,
                           autocommit=True, row_factory=dict_row)

def current_user():
    return logins.get(session.get("token"))

def db():
    """One connection per page, opened as the logged-in person's own database role."""
    if "conn" not in g:
        user = current_user()
        g.conn = connect(user["username"], user["password"])
    return g.conn

def close_db(error=None):
    conn = g.pop("conn", None)
    if conn is not None:
        conn.close()

# Values are always passed separately (%s), never glued into the SQL text.
# This is what protects the website from SQL injection.
def query(sql, params=None):
    return db().execute(sql, params).fetchall()

def query_one(sql, params=None):
    return db().execute(sql, params).fetchone()

def change(sql, params, success):
    """Run one INSERT, UPDATE, DELETE or function call and show the result."""
    try:
        result = db().execute(sql, params)
        if result.rowcount == 0:
            flash("Nothing was changed.", "refused")
            return False
        flash(success, "success")
        return True
    except psycopg.errors.RaiseException as e:
        # A trigger or function said no with RAISE EXCEPTION: show its reason
        flash(e.diag.message_primary + ".", "refused")
    except psycopg.errors.InsufficientPrivilege:
        flash("Your role is not allowed to do this.", "refused")
    except psycopg.errors.UniqueViolation as e:
        if e.diag.constraint_name == "users_email_key":
            flash("This email is already registered.", "refused")
        else:
            flash("This already exists.", "refused")
    except (psycopg.DataError, psycopg.IntegrityError) as e:
        print(e)
        flash("The database did not accept these values. Check them and try again.", "refused")
    return False

def require_role(role):
    """Used before every page. Returns None when the person may continue."""
    user = current_user()
    if user is None:
        return redirect(url_for("login"))
    if user["role"] != role:
        return render_template("error.html", title="No access",
                               text=f"This page is for the {role} role. "
                                    f"You are logged in as {user['role']}."), 403
