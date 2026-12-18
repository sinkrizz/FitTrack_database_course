-- A. Past classes: attendance history (2 weeks back)
SET session_replication_role = replica;

INSERT INTO bookings (user_id, class_id, status, booked_at)
SELECT u.user_id, c.class_id,
       CASE WHEN (u.user_id + c.class_id) % 5 = 0 THEN 'no_show' ELSE 'attended' END,
       c.starts_at - INTERVAL '1 day'
FROM users u
CROSS JOIN classes c
WHERE u.role = 'member'
  AND c.starts_at < now()
  AND c.max_participants >= 10
  AND (u.user_id + c.class_id) % 4 = 0
  AND EXISTS (SELECT 1 FROM memberships m          
              WHERE m.user_id = u.user_id
                AND m.status IN ('active', 'expired')
                AND c.starts_at::date BETWEEN m.start_date AND m.end_date);

SET session_replication_role = DEFAULT;

-- recount seats for every class
UPDATE classes c SET booked_count =
    (SELECT COUNT(*) FROM bookings b
     WHERE b.class_id = c.class_id AND b.status <> 'cancelled');

-- B. Future classes: real bookings that go through the booking rules.
DO $$
DECLARE r RECORD; ok INT := 0; refused INT := 0;
BEGIN
    FOR r IN SELECT u.user_id, c.class_id
             FROM users u CROSS JOIN classes c
             WHERE u.role = 'member' AND c.starts_at > now()
               AND (u.user_id + c.class_id) % 4 = 0
             ORDER BY c.starts_at
    LOOP
        BEGIN
            INSERT INTO bookings (user_id, class_id) VALUES (r.user_id, r.class_id);
            ok := ok + 1;
        EXCEPTION WHEN OTHERS THEN
            refused := refused + 1;
        END;
    END LOOP;
    RAISE NOTICE '% bookings made, % refused by the rules', ok, refused;
END $$;

-- C. Cancel a few, so the cancellation report has data (seats are freed by the trigger)
UPDATE bookings SET status = 'cancelled', cancelled_at = now()
WHERE booking_id IN (SELECT booking_id FROM bookings b JOIN classes c USING (class_id)
                     WHERE b.status = 'booked' AND c.starts_at > now() + INTERVAL '3 days'
                     ORDER BY booking_id LIMIT 5);

SELECT status, COUNT(*) FROM bookings GROUP BY status;