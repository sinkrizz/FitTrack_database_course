"""Pages for trainers. Row level security shows a trainer only the bookings
of their own classes."""
from flask import Blueprint, abort, redirect, render_template, request, url_for

from db import change, query, query_one, require_role

pages = Blueprint("trainer", __name__, url_prefix="/trainer")

@pages.before_request
def check_role():
    return require_role("trainer")

# The trainer_id of the person who is logged in
MY_TRAINER_ID = """(SELECT t.trainer_id FROM trainers t
                    JOIN users u ON u.user_id = t.user_id
                    WHERE u.db_username = current_user)"""

@pages.route("/")
def my_classes():
    upcoming = query(f"""
        SELECT s.*, s.starts_at::date AS day FROM class_schedule s
        WHERE s.trainer_id = {MY_TRAINER_ID} AND s.ends_at > now()
        ORDER BY s.starts_at
    """)
    past = query(f"""
        SELECT s.class_id, s.class_name, s.room_name, s.starts_at,
               COUNT(b.booking_id) FILTER (WHERE b.status = 'attended') AS attended,
               COUNT(b.booking_id) FILTER (WHERE b.status = 'no_show')  AS no_show,
               COUNT(b.booking_id) FILTER (WHERE b.status = 'booked')   AS to_mark
        FROM class_schedule s
        LEFT JOIN bookings b ON b.class_id = s.class_id
        WHERE s.trainer_id = {MY_TRAINER_ID} AND s.ends_at <= now()
        GROUP BY s.class_id, s.class_name, s.room_name, s.starts_at
        ORDER BY COUNT(b.booking_id) FILTER (WHERE b.status = 'booked') > 0 DESC, s.starts_at DESC
        LIMIT 20
    """)
    return render_template("trainer_classes.html", upcoming=upcoming, past=past)

@pages.route("/schedule")
def schedule():
    classes = query("""SELECT s.*, s.starts_at::date AS day FROM class_schedule s
                       WHERE s.starts_at > now() ORDER BY s.starts_at""")
    return render_template("trainer_schedule.html", classes=classes)

@pages.route("/class/<int:class_id>")
def class_page(class_id):
    one_class = query_one(f"""
        SELECT s.*, s.starts_at <= now() AS started FROM class_schedule s
        WHERE s.class_id = %s AND s.trainer_id = {MY_TRAINER_ID}
    """, (class_id,))
    if one_class is None:
        abort(404)
    people = query("""
        SELECT b.booking_id, b.status, u.full_name, u.phone
        FROM bookings b JOIN users u ON u.user_id = b.user_id
        WHERE b.class_id = %s ORDER BY b.status = 'cancelled', u.full_name
    """, (class_id,))
    return render_template("class.html", c=one_class, people=people, candidates=[])

@pages.route("/class/<int:class_id>/attendance/<int:booking_id>", methods=["POST"])
def attendance(class_id, booking_id):
    change("UPDATE bookings SET status = %s WHERE booking_id = %s",
           (request.form["status"], booking_id), "Attendance saved.")
    return redirect(url_for("trainer.class_page", class_id=class_id))
