ALTER TABLE bookings DISABLE TRIGGER trg_check_booking;

INSERT INTO bookings (user_id, class_id, status, booked_at)
SELECT u.user_id, c.class_id,
       CASE WHEN random() < 0.85 THEN 'attended' ELSE 'no_show' END,
       c.starts_at - INTERVAL '1 day'
FROM classes c
JOIN users u ON u.role = 'member' AND (u.user_id + c.class_id) % 4 = 0
WHERE c.starts_at < now();

ALTER TABLE bookings ENABLE TRIGGER trg_check_booking;