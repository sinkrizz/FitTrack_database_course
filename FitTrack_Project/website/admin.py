"""Pages for the admin: people, memberships, payments, classes and reports."""
from flask import Blueprint, abort, redirect, render_template, request, url_for

from db import change, query, query_one, require_role

pages = Blueprint("admin", __name__, url_prefix="/admin")

@pages.before_request
def check_role():
    return require_role("admin")

# ---------- Overview ----------

@pages.route("/")
def overview():
    numbers = query_one("""
        SELECT (SELECT COUNT(DISTINCT user_id) FROM memberships
                WHERE status = 'active' AND CURRENT_DATE BETWEEN start_date AND end_date) AS active_members,
               (SELECT COALESCE(SUM(amount), 0) FROM payments
                WHERE paid_at >= date_trunc('month', now()))                     AS month_revenue,
               (SELECT COALESCE(SUM(balance), 0) FROM membership_status
                WHERE status = 'pending')                                        AS still_owed,
               (SELECT COUNT(*) FROM bookings b JOIN classes c ON c.class_id = b.class_id
                WHERE b.status = 'booked' AND c.starts_at > now())               AS upcoming_bookings,
               (SELECT COUNT(*) FROM memberships
                WHERE status = 'active' AND end_date < CURRENT_DATE)             AS to_expire
    """)
    classes = query("""
        SELECT s.*, s.starts_at::date AS day FROM class_schedule s
        WHERE s.ends_at > now() ORDER BY s.starts_at LIMIT 5
    """)
    unpaid = query("""
        SELECT s.*, m.user_id FROM membership_status s
        JOIN memberships m ON m.membership_id = s.membership_id
        WHERE s.status = 'pending' AND s.balance > 0 ORDER BY s.start_date
    """)
    # Ending soon and nothing newer bought yet
    ending = query("""
        SELECT s.*, m.user_id FROM membership_status s
        JOIN memberships m ON m.membership_id = s.membership_id
        WHERE s.status = 'active' AND s.end_date BETWEEN CURRENT_DATE AND CURRENT_DATE + 14
          AND NOT EXISTS (SELECT 1 FROM memberships later
                          WHERE later.user_id = m.user_id AND later.status IN ('pending', 'active')
                            AND later.start_date > m.start_date)
        ORDER BY s.end_date
    """)
    return render_template("admin_overview.html", numbers=numbers, classes=classes,
                           unpaid=unpaid, ending=ending)

@pages.route("/expire", methods=["POST"])
def expire():
    count = query_one("SELECT COUNT(*) AS n FROM memberships "
                      "WHERE status = 'active' AND end_date < CURRENT_DATE")["n"]
    change("SELECT expire_memberships()", None, f"Memberships marked as expired: {count}.")
    return redirect(url_for("admin.overview"))

# ---------- Members ----------

@pages.route("/members")
def members():
    search = request.args.get("search", "").strip()
    rows = query("""
        SELECT u.user_id, u.full_name, u.email, u.phone, u.db_username,
               s.plan, s.status, s.end_date, s.payment_status
        FROM users u
        LEFT JOIN LATERAL (
            SELECT ms.* FROM membership_status ms
            JOIN memberships m ON m.membership_id = ms.membership_id
            WHERE m.user_id = u.user_id
            ORDER BY (ms.status = 'active' AND CURRENT_DATE BETWEEN ms.start_date AND ms.end_date) DESC,
                     ms.end_date DESC
            LIMIT 1
        ) s ON true
        WHERE u.role = 'member'
          AND (u.full_name ILIKE %(like)s OR u.email ILIKE %(like)s OR u.phone ILIKE %(like)s)
        ORDER BY u.full_name
    """, {"like": f"%{search}%"})
    return render_template("admin_members.html", members=rows, search=search)

@pages.route("/register", methods=["POST"])
def register():
    f = request.form
    role = "trainer" if f["role"] == "trainer" else "member"
    created = change("SELECT register_user(%s, %s, %s, %s, %s, %s, %s)",
                     (f["full_name"], f["email"], f["phone"], role, f.get("specialization"),
                      f["username"].strip(), f["password"]),
                     f"{f['full_name']} is registered and can log in as {f['username'].strip()}.")
    if role == "trainer":
        return redirect(url_for("admin.trainers"))
    if created:
        new = query_one("SELECT user_id FROM users WHERE db_username = %s", (f["username"].strip(),))
        return redirect(url_for("admin.member", user_id=new["user_id"]))
    return redirect(url_for("admin.members"))

@pages.route("/members/<int:user_id>")
def member(user_id):
    person = query_one("SELECT * FROM users WHERE user_id = %s AND role = 'member'", (user_id,))
    if person is None:
        abort(404)
    memberships = query("""
        SELECT s.* FROM membership_status s
        JOIN memberships m ON m.membership_id = s.membership_id
        WHERE m.user_id = %s ORDER BY s.start_date DESC
    """, (user_id,))
    payments = query("""
        SELECT pay.*, p.name AS plan FROM payments pay
        JOIN memberships m      ON m.membership_id = pay.membership_id
        JOIN membership_plans p ON p.plan_id = m.plan_id
        WHERE m.user_id = %s ORDER BY pay.paid_at DESC
    """, (user_id,))
    bookings = query("""
        SELECT b.status, s.* FROM bookings b
        JOIN class_schedule s ON s.class_id = b.class_id
        WHERE b.user_id = %s ORDER BY s.starts_at DESC LIMIT 15
    """, (user_id,))
    # A renewal starts the day after the current membership ends
    next_start = query_one("""
        SELECT GREATEST(CURRENT_DATE, MAX(end_date) + 1) AS day FROM memberships
        WHERE user_id = %s AND status IN ('pending', 'active')
    """, (user_id,))["day"]
    plans = query("SELECT * FROM membership_plans ORDER BY price")
    return render_template("admin_member.html", person=person, memberships=memberships,
                           payments=payments, bookings=bookings, plans=plans, next_start=next_start)

@pages.route("/members/<int:user_id>/login", methods=["POST"])
def give_login(user_id):
    username = request.form["username"].strip()
    change("SELECT create_login(%s, %s, %s)", (user_id, username, request.form["password"]),
           f"Login created. The username is {username}.")
    return redirect(url_for("admin.member", user_id=user_id))

@pages.route("/members/<int:user_id>/membership", methods=["POST"])
def add_membership(user_id):
    # The plan decides the end date. The status starts as pending until it is paid.
    change("""INSERT INTO memberships (user_id, plan_id, start_date, end_date)
              SELECT %(user)s, plan_id, %(start)s::date, %(start)s::date + duration_days
              FROM membership_plans WHERE plan_id = %(plan)s""",
           {"user": user_id, "start": request.form["start_date"], "plan": request.form["plan_id"]},
           "Membership added. It becomes active when it is fully paid.")
    return redirect(url_for("admin.member", user_id=user_id))

@pages.route("/members/<int:user_id>/payment/<int:membership_id>", methods=["POST"])
def add_payment(user_id, membership_id):
    # Trigger process_payment refuses overpaying and activates a fully paid membership
    change("INSERT INTO payments (membership_id, amount, method) VALUES (%s, %s, %s)",
           (membership_id, request.form["amount"], request.form["method"]), "Payment saved.")
    return redirect(url_for("admin.member", user_id=user_id))

@pages.route("/members/<int:user_id>/cancel-membership/<int:membership_id>", methods=["POST"])
def cancel_membership(user_id, membership_id):
    # Only a membership nobody has paid for yet
    change("""UPDATE memberships m SET status = 'cancelled'
              WHERE membership_id = %s AND status = 'pending'
                AND NOT EXISTS (SELECT 1 FROM payments p WHERE p.membership_id = m.membership_id)""",
           (membership_id,), "Membership cancelled.")
    return redirect(url_for("admin.member", user_id=user_id))

# ---------- Trainers ----------

@pages.route("/trainers")
def trainers():
    rows = query("""
        SELECT u.full_name, u.email, u.phone, u.db_username, t.specialization,
               COUNT(c.class_id) FILTER (WHERE c.starts_at > now()) AS upcoming
        FROM trainers t
        JOIN users u ON u.user_id = t.user_id
        LEFT JOIN classes c ON c.trainer_id = t.trainer_id
        GROUP BY t.trainer_id, u.user_id
        ORDER BY u.full_name
    """)
    return render_template("admin_trainers.html", trainers=rows)

# ---------- Classes ----------

@pages.route("/classes")
def classes():
    schedule = query("""SELECT s.*, s.starts_at::date AS day FROM class_schedule s
                        WHERE s.ends_at > now() ORDER BY s.starts_at""")
    types = query("SELECT * FROM class_types ORDER BY name")
    rooms = query("SELECT * FROM rooms ORDER BY name")
    trainer_list = query("""SELECT t.trainer_id, u.full_name, t.specialization
                            FROM trainers t JOIN users u ON u.user_id = t.user_id
                            ORDER BY u.full_name""")
    return render_template("admin_classes.html", classes=schedule, types=types,
                           rooms=rooms, trainers=trainer_list)

@pages.route("/classes/add", methods=["POST"])
def add_class():
    # Trigger check_class refuses a busy room or trainer and too many seats
    change("""INSERT INTO classes (class_type_id, trainer_id, room_id, starts_at, ends_at, max_participants)
              VALUES (%(type)s, %(trainer)s, %(room)s,
                      %(day)s::date + %(time)s::time,
                      %(day)s::date + %(time)s::time + make_interval(mins => %(minutes)s::int),
                      %(seats)s)""",
           request.form.to_dict(), "Class added to the schedule.")
    return redirect(url_for("admin.classes"))

@pages.route("/class/<int:class_id>")
def class_page(class_id):
    one_class = query_one("SELECT s.*, s.starts_at <= now() AS started "
                          "FROM class_schedule s WHERE s.class_id = %s", (class_id,))
    if one_class is None:
        abort(404)
    people = query("""
        SELECT b.booking_id, b.status, u.user_id, u.full_name, u.phone
        FROM bookings b JOIN users u ON u.user_id = b.user_id
        WHERE b.class_id = %s ORDER BY b.status = 'cancelled', u.full_name
    """, (class_id,))
    # Members who are not in this class yet
    candidates = query("""
        SELECT u.user_id, u.full_name FROM users u
        WHERE u.role = 'member'
          AND NOT EXISTS (SELECT 1 FROM bookings b
                          WHERE b.user_id = u.user_id AND b.class_id = %s AND b.status = 'booked')
        ORDER BY u.full_name
    """, (class_id,))
    return render_template("class.html", c=one_class, people=people, candidates=candidates)

@pages.route("/class/<int:class_id>/seats", methods=["POST"])
def change_seats(class_id):
    seats = request.form["seats"]
    change("UPDATE classes SET max_participants = %s WHERE class_id = %s",
           (seats, class_id), f"The class now has {seats} seats.")
    return redirect(url_for("admin.class_page", class_id=class_id))

@pages.route("/class/<int:class_id>/book", methods=["POST"])
def book_member(class_id):
    change("INSERT INTO bookings (user_id, class_id) VALUES (%s, %s)",
           (request.form["user_id"], class_id), "Member booked into the class.")
    return redirect(url_for("admin.class_page", class_id=class_id))

@pages.route("/class/<int:class_id>/cancel/<int:booking_id>", methods=["POST"])
def cancel_booking(class_id, booking_id):
    change("SELECT cancel_booking(%s)", (booking_id,), "Booking cancelled and the seat is free.")
    return redirect(url_for("admin.class_page", class_id=class_id))

@pages.route("/class/<int:class_id>/attendance/<int:booking_id>", methods=["POST"])
def attendance(class_id, booking_id):
    change("UPDATE bookings SET status = %s WHERE booking_id = %s",
           (request.form["status"], booking_id), "Attendance saved.")
    return redirect(url_for("admin.class_page", class_id=class_id))

@pages.route("/class/<int:class_id>/delete", methods=["POST"])
def delete_class(class_id):
    # Only a class that nobody ever booked, so no history is lost
    if change("""DELETE FROM classes c WHERE class_id = %s
                 AND NOT EXISTS (SELECT 1 FROM bookings b WHERE b.class_id = c.class_id)""",
              (class_id,), "Class removed from the schedule."):
        return redirect(url_for("admin.classes"))
    return redirect(url_for("admin.class_page", class_id=class_id))

# ---------- Reports ----------

@pages.route("/reports")
def reports():
    months = query("""
        WITH monthly AS (
            SELECT date_trunc('month', paid_at)::date AS month, SUM(amount) AS revenue
            FROM payments GROUP BY 1
        )
        SELECT month, revenue, SUM(revenue) OVER (ORDER BY month) AS running_total
        FROM monthly ORDER BY month DESC LIMIT 6
    """)
    plans = query("""
        SELECT p.name AS plan,
               COUNT(m.membership_id) FILTER (WHERE m.status = 'active') AS active,
               COALESCE(SUM(pay.paid), 0) AS revenue
        FROM membership_plans p
        LEFT JOIN memberships m ON m.plan_id = p.plan_id
        LEFT JOIN (SELECT membership_id, SUM(amount) AS paid
                   FROM payments GROUP BY membership_id) pay ON pay.membership_id = m.membership_id
        GROUP BY p.plan_id, p.name ORDER BY revenue DESC
    """)
    attendance_rows = query("""
        SELECT s.class_name,
               COUNT(*) FILTER (WHERE b.status = 'attended') AS attended,
               COUNT(*) FILTER (WHERE b.status = 'no_show')  AS no_show,
               ROUND(100.0 * COUNT(*) FILTER (WHERE b.status = 'attended') / COUNT(*)) AS percent
        FROM bookings b JOIN class_schedule s ON s.class_id = b.class_id
        WHERE b.status IN ('attended', 'no_show')
        GROUP BY s.class_name ORDER BY percent DESC
    """)
    trainer_rows = query("""
        SELECT trainer_name, COUNT(*) AS classes, SUM(booked_count) AS participants,
               ROUND(100.0 * SUM(booked_count) / SUM(max_participants)) AS percent
        FROM class_schedule GROUP BY trainer_id, trainer_name ORDER BY classes DESC
    """)
    top_members = query("""
        SELECT u.user_id, u.full_name, COUNT(*) AS visits,
               RANK() OVER (ORDER BY COUNT(*) DESC) AS place
        FROM bookings b JOIN users u ON u.user_id = b.user_id
        WHERE b.status = 'attended'
        GROUP BY u.user_id, u.full_name ORDER BY place, u.full_name LIMIT 10
    """)
    to_invite = query("""
        SELECT u.user_id, u.full_name, u.phone, m.end_date
        FROM users u
        JOIN memberships m ON m.user_id = u.user_id AND m.status = 'active'
                          AND CURRENT_DATE BETWEEN m.start_date AND m.end_date
        WHERE NOT EXISTS (SELECT 1 FROM bookings b JOIN classes c ON c.class_id = b.class_id
                          WHERE b.user_id = u.user_id AND b.status = 'booked' AND c.starts_at > now())
        ORDER BY u.full_name
    """)
    return render_template("admin_reports.html", months=months, plans=plans,
                           attendance=attendance_rows, trainers=trainer_rows,
                           top_members=top_members, to_invite=to_invite)
