-- Check every new booking
CREATE OR REPLACE FUNCTION check_booking() RETURNS TRIGGER AS $$
DECLARE
    c classes%ROWTYPE;
    m memberships%ROWTYPE;
    max_week INT;
    week_count INT;
BEGIN
    -- lock the class row so two people can't take the last seat at once
    SELECT * INTO c FROM classes WHERE class_id = NEW.class_id FOR UPDATE;

    IF c.starts_at <= now() THEN
        RAISE EXCEPTION 'Cannot book a class that has already started';
    END IF;

    IF (SELECT role FROM users WHERE user_id = NEW.user_id) <> 'member' THEN
        RAISE EXCEPTION 'Only members can book classes';
    END IF;

    SELECT * INTO m FROM memberships
    WHERE user_id = NEW.user_id AND status = 'active'
      AND c.starts_at::date BETWEEN start_date AND end_date
    ORDER BY end_date DESC LIMIT 1;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No active, paid membership on the class date';
    END IF;

    IF c.booked_count >= c.max_participants THEN
        RAISE EXCEPTION 'Class is full (% of % seats taken)', c.booked_count, c.max_participants;
    END IF;

    IF EXISTS (SELECT 1 FROM bookings b JOIN classes c2 ON c2.class_id = b.class_id
               WHERE b.user_id = NEW.user_id AND b.status = 'booked'
                 AND c2.starts_at < c.ends_at AND c2.ends_at > c.starts_at) THEN
        RAISE EXCEPTION 'You already have a class at this time';
    END IF;

    SELECT max_classes_per_week INTO max_week FROM membership_plans WHERE plan_id = m.plan_id;
    IF max_week IS NOT NULL THEN
        SELECT COUNT(*) INTO week_count FROM bookings b JOIN classes c2 ON c2.class_id = b.class_id
        WHERE b.user_id = NEW.user_id AND b.status = 'booked'
          AND date_trunc('week', c2.starts_at) = date_trunc('week', c.starts_at);
        IF week_count >= max_week THEN
            RAISE EXCEPTION 'Weekly limit reached (% classes per week)', max_week;
        END IF;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_check_booking BEFORE INSERT ON bookings
FOR EACH ROW EXECUTE FUNCTION check_booking();

-- Keep seat count up to date automatically
CREATE OR REPLACE FUNCTION update_seats() RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'INSERT' AND NEW.status = 'booked' THEN
        UPDATE classes SET booked_count = booked_count + 1 WHERE class_id = NEW.class_id;
    ELSIF TG_OP = 'UPDATE' AND OLD.status = 'booked' AND NEW.status = 'cancelled' THEN
        UPDATE classes SET booked_count = booked_count - 1 WHERE class_id = NEW.class_id;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_update_seats AFTER INSERT OR UPDATE OF status ON bookings
FOR EACH ROW EXECUTE FUNCTION update_seats();

-- Cancel a booking (not allowed within 2 hours of the class)
CREATE OR REPLACE FUNCTION cancel_booking(p_booking_id INT) RETURNS VOID AS $$
DECLARE
    b bookings%ROWTYPE;
    class_start TIMESTAMP;
BEGIN
    SELECT * INTO b FROM bookings WHERE booking_id = p_booking_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Booking % not found', p_booking_id;
    END IF;
    IF b.status <> 'booked' THEN
        RAISE EXCEPTION 'Booking is already %', b.status;
    END IF;
    SELECT starts_at INTO class_start FROM classes WHERE class_id = b.class_id;
    IF class_start - now() < INTERVAL '2 hours' THEN
        RAISE EXCEPTION 'Too late to cancel: less than 2 hours before the class';
    END IF;
    UPDATE bookings SET status = 'cancelled', cancelled_at = now()
    WHERE booking_id = p_booking_id;
END;
$$ LANGUAGE plpgsql;