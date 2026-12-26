-- Memberships and revenue per plan
SELECT p.name AS plan,
       COUNT(m.membership_id) FILTER (WHERE m.status = 'active')  AS active,
       COUNT(m.membership_id) FILTER (WHERE m.status = 'expired') AS expired,
       COALESCE(SUM(pay.amount), 0) AS revenue
FROM membership_plans p
LEFT JOIN memberships m ON m.plan_id = p.plan_id
LEFT JOIN payments pay ON pay.membership_id = m.membership_id
GROUP BY p.name ORDER BY revenue DESC;

-- Memberships expiring in the next 30 days
SELECT u.full_name, u.phone, p.name AS plan, m.end_date,
       m.end_date - CURRENT_DATE AS days_left
FROM memberships m
JOIN users u ON u.user_id = m.user_id
JOIN membership_plans p ON p.plan_id = m.plan_id
WHERE m.status = 'active' AND m.end_date <= CURRENT_DATE + 30
ORDER BY m.end_date;

-- Unpaid balances
SELECT u.full_name, p.name AS plan, p.price,
       COALESCE(SUM(pay.amount), 0) AS paid,
       p.price - COALESCE(SUM(pay.amount), 0) AS still_owed
FROM memberships m
JOIN users u ON u.user_id = m.user_id
JOIN membership_plans p ON p.plan_id = m.plan_id
LEFT JOIN payments pay ON pay.membership_id = m.membership_id
GROUP BY m.membership_id, u.full_name, p.name, p.price
HAVING p.price - COALESCE(SUM(pay.amount), 0) > 0;

-- Upcoming classes: seats taken and free
SELECT c.class_id, ct.name AS class, u.full_name AS trainer, c.starts_at,
       c.booked_count, c.max_participants,
       c.max_participants - c.booked_count AS free_seats,
       ROUND(100.0 * c.booked_count / c.max_participants, 1) AS percent_full
FROM classes c
JOIN class_types ct ON ct.class_type_id = c.class_type_id
JOIN trainers t ON t.trainer_id = c.trainer_id
JOIN users u ON u.user_id = t.user_id
WHERE c.starts_at > now()
ORDER BY c.starts_at;

-- Attendance rate per class type
SELECT ct.name AS class,
       COUNT(*) FILTER (WHERE b.status = 'attended') AS attended,
       COUNT(*) FILTER (WHERE b.status = 'no_show')  AS no_shows,
       ROUND(100.0 * COUNT(*) FILTER (WHERE b.status = 'attended') / COUNT(*), 1) AS attendance_percent
FROM bookings b
JOIN classes c ON c.class_id = b.class_id
JOIN class_types ct ON ct.class_type_id = c.class_type_id
WHERE b.status IN ('attended', 'no_show')
GROUP BY ct.name;

-- Top 10 most active members (window function RANK)
SELECT u.full_name, COUNT(*) AS visits,
       RANK() OVER (ORDER BY COUNT(*) DESC) AS rank
FROM bookings b
JOIN users u ON u.user_id = b.user_id
WHERE b.status = 'attended'
GROUP BY u.full_name
ORDER BY rank LIMIT 10;

-- Trainer workload
SELECT u.full_name AS trainer,
       COUNT(DISTINCT c.class_id) AS classes,
       COUNT(b.booking_id) FILTER (WHERE b.status IN ('booked', 'attended')) AS participants
FROM trainers t
JOIN users u ON u.user_id = t.user_id
JOIN classes c ON c.trainer_id = t.trainer_id
LEFT JOIN bookings b ON b.class_id = c.class_id
GROUP BY u.full_name;

-- Monthly revenue with running total (CTE + window)
WITH monthly AS (
    SELECT date_trunc('month', paid_at)::date AS month, SUM(amount) AS revenue
    FROM payments GROUP BY 1
)
SELECT month, revenue, SUM(revenue) OVER (ORDER BY month) AS running_total
FROM monthly ORDER BY month;

-- Bookings and cancellations per day
SELECT c.starts_at::date AS day,
       COUNT(*) FILTER (WHERE b.status = 'booked')    AS booked,
       COUNT(*) FILTER (WHERE b.status = 'cancelled') AS cancelled
FROM bookings b
JOIN classes c ON c.class_id = b.class_id
WHERE c.starts_at > now()
GROUP BY 1 ORDER BY 1;

-- Members who never booked anything (subquery)
SELECT u.full_name, u.email
FROM users u
WHERE u.role = 'member'
  AND NOT EXISTS (SELECT 1 FROM bookings b WHERE b.user_id = u.user_id);

-- Attendance per member, ranked (HAVING + RANK)
SELECT u.full_name,
       COUNT(*) FILTER (WHERE b.status = 'attended') AS attended,
       COUNT(*) FILTER (WHERE b.status = 'no_show')  AS no_show,
       ROUND(100.0 * COUNT(*) FILTER (WHERE b.status = 'attended')
             / COUNT(*) FILTER (WHERE b.status IN ('attended','no_show')), 1) AS attendance_pct,
       RANK() OVER (ORDER BY COUNT(*) FILTER (WHERE b.status = 'attended') DESC) AS place
FROM users u
JOIN bookings b ON b.user_id = u.user_id
WHERE u.role = 'member'
GROUP BY u.user_id, u.full_name
HAVING COUNT(*) FILTER (WHERE b.status IN ('attended','no_show')) > 0
ORDER BY place;

-- NOT EXISTS: active members with no upcoming booking (to invite them)
SELECT u.full_name, u.email, m.end_date
FROM users u
JOIN memberships m ON m.user_id = u.user_id AND m.status = 'active'
WHERE NOT EXISTS (SELECT 1 FROM bookings b
                  JOIN classes c ON c.class_id = b.class_id
                  WHERE b.user_id = u.user_id
                    AND b.status = 'booked'
                    AND c.starts_at > now())
ORDER BY u.full_name;

-- Demo for the query above: cancel Bakyt's bookings, run it, then undo
BEGIN;
UPDATE bookings SET status = 'cancelled', cancelled_at = now()
WHERE user_id = 4 AND status = 'booked';

SELECT u.full_name, u.email, m.end_date
FROM users u
JOIN memberships m ON m.user_id = u.user_id AND m.status = 'active'
WHERE NOT EXISTS (SELECT 1 FROM bookings b
                  JOIN classes c ON c.class_id = b.class_id
                  WHERE b.user_id = u.user_id
                    AND b.status = 'booked'
                    AND c.starts_at > now())
ORDER BY u.full_name;
ROLLBACK;

-- EXISTS: members who attended at least one Yoga class
SELECT u.full_name
FROM users u
WHERE EXISTS (SELECT 1 FROM bookings b
              JOIN classes c      ON c.class_id = b.class_id
              JOIN class_types ct ON ct.class_type_id = c.class_type_id
              WHERE b.user_id = u.user_id
                AND b.status = 'attended'
                AND ct.name = 'Yoga')
ORDER BY u.full_name;

-- CTE + subquery: members who paid more than the average member
WITH totals AS (
    SELECT m.user_id, SUM(p.amount) AS total
    FROM payments p
    JOIN memberships m ON m.membership_id = p.membership_id
    GROUP BY m.user_id
)
SELECT u.full_name, t.total,
       ROUND((SELECT AVG(total) FROM totals), 2) AS average
FROM totals t
JOIN users u ON u.user_id = t.user_id
WHERE t.total > (SELECT AVG(total) FROM totals)
ORDER BY t.total DESC;