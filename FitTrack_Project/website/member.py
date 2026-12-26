"""Pages for members. Row level security returns only the member's own
memberships, payments and bookings, so there is no WHERE user_id = ... here."""
from flask import Blueprint, redirect, render_template, request, url_for

from db import change, query, query_one, require_role

pages = Blueprint("member", __name__, url_prefix="/member")

@pages.before_request
def check_role():
    return require_role("member")

# The membership that matters now: the valid one, else a future or unpaid one, else the last
CURRENT_MEMBERSHIP = """
    SELECT s.*, p.max_classes_per_week,
           s.status = 'active' AND CURRENT_DATE BETWEEN s.start_date AND s.end_date AS valid_now
    FROM membership_status s
    JOIN membership_plans p ON p.name = s.plan
    ORDER BY valid_now DESC, s.end_date >= CURRENT_DATE DESC, s.status = 'active' DESC,
             s.end_date DESC
    LIMIT 1
"""

@pages.route("/")
def my_bookings():
    upcoming = query("""
        SELECT s.*, b.booking_id, s.starts_at::date AS day
        FROM bookings b
        JOIN class_schedule s ON s.class_id = b.class_id
        WHERE b.status = 'booked' AND s.starts_at > now()
        ORDER BY s.starts_at
    """)
    history = query("""
        SELECT s.class_name, s.trainer_name, s.starts_at, b.status
        FROM bookings b
        JOIN class_schedule s ON s.class_id = b.class_id
        WHERE b.status <> 'booked' OR s.starts_at <= now()
        ORDER BY s.starts_at DESC
        LIMIT 20
    """)
    this_week = query_one("""
        SELECT COUNT(*) AS classes
        FROM bookings b
        JOIN classes c ON c.class_id = b.class_id
        WHERE b.status <> 'cancelled'
          AND date_trunc('week', c.starts_at) = date_trunc('week', now()::timestamp)
    """)
    return render_template("member_bookings.html", membership=query_one(CURRENT_MEMBERSHIP),
                           upcoming=upcoming, history=history, this_week=this_week["classes"])

@pages.route("/classes")
def classes():
    chosen = request.args.get("type", type=int)
    schedule = query("""
        SELECT s.*, s.starts_at::date AS day,
               EXISTS (SELECT 1 FROM bookings b
                       WHERE b.class_id = s.class_id AND b.status = 'booked') AS booked_by_me
        FROM class_schedule s
        WHERE s.starts_at > now()
          AND (%(type)s::int IS NULL OR s.class_type_id = %(type)s)
        ORDER BY s.starts_at
    """, {"type": chosen})
    types = query("SELECT class_type_id, name FROM class_types ORDER BY name")
    return render_template("member_classes.html", classes=schedule, types=types, chosen=chosen)

@pages.route("/membership")
def membership():
    memberships = query("SELECT * FROM membership_status ORDER BY start_date DESC")
    payments = query("""
        SELECT pay.paid_at, pay.amount, pay.method, p.name AS plan
        FROM payments pay
        JOIN memberships m      ON m.membership_id = pay.membership_id
        JOIN membership_plans p ON p.plan_id = m.plan_id
        ORDER BY pay.paid_at DESC
    """)
    plans = query("SELECT * FROM membership_plans ORDER BY price")
    return render_template("member_membership.html", memberships=memberships,
                           payments=payments, plans=plans)

@pages.route("/book/<int:class_id>", methods=["POST"])
def book(class_id):
    # Trigger check_booking checks the rules, trigger update_seats takes the seat
    change("""INSERT INTO bookings (user_id, class_id)
              SELECT user_id, %s FROM users WHERE db_username = current_user""",
           (class_id,), "Class booked. See you there!")
    return redirect(url_for("member.classes", type=request.args.get("type"),
                            _anchor=f"class-{class_id}"))

@pages.route("/cancel/<int:booking_id>", methods=["POST"])
def cancel(booking_id):
    # Function cancel_booking checks the 2-hour rule, trigger update_seats frees the seat
    change("SELECT cancel_booking(%s)", (booking_id,),
           "Booking cancelled. Your seat is free for someone else.")
    return redirect(url_for("member.my_bookings"))
