CREATE OR REPLACE VIEW class_schedule AS
SELECT c.class_id, c.class_type_id, ct.name AS class_name,
       c.trainer_id, u.full_name AS trainer_name, r.name AS room_name,
       c.starts_at, c.ends_at, c.max_participants, c.booked_count,
       c.max_participants - c.booked_count AS free_seats
FROM classes c
JOIN class_types ct ON ct.class_type_id = c.class_type_id
JOIN trainers t     ON t.trainer_id = c.trainer_id
JOIN users u        ON u.user_id = t.user_id
JOIN rooms r        ON r.room_id = c.room_id;

GRANT SELECT ON class_schedule TO fittrack_admin, fittrack_trainer, fittrack_member;

CREATE OR REPLACE FUNCTION create_login(p_user_id INT, p_username TEXT, p_password TEXT)
RETURNS VOID AS $$
DECLARE
    v_user users%ROWTYPE;
BEGIN
    SELECT * INTO v_user FROM users WHERE user_id = p_user_id;
    IF NOT FOUND OR v_user.role NOT IN ('member', 'trainer') THEN
        RAISE EXCEPTION 'Only members and trainers can get a login here';
    END IF;
    IF v_user.db_username IS NOT NULL THEN
        RAISE EXCEPTION '% already has a login', v_user.full_name;
    END IF;
    IF p_username !~ '^[a-z][a-z0-9_]{2,29}$' THEN
        RAISE EXCEPTION 'Username needs 3 to 30 small letters, digits or _ and must start with a letter';
    END IF;
    IF p_username LIKE 'pg\_%' OR EXISTS (SELECT 1 FROM pg_roles WHERE rolname = p_username) THEN
        RAISE EXCEPTION 'Username % is already taken', p_username;
    END IF;
    IF length(p_password) < 8 THEN
        RAISE EXCEPTION 'Password needs at least 8 characters';
    END IF;

    EXECUTE format('CREATE ROLE %I LOGIN PASSWORD %L IN ROLE %I',
                   p_username, p_password, 'fittrack_' || v_user.role);
    UPDATE users SET db_username = p_username WHERE user_id = p_user_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

CREATE OR REPLACE FUNCTION register_user(p_full_name TEXT, p_email TEXT, p_phone TEXT,
                                         p_role TEXT, p_specialization TEXT,
                                         p_username TEXT, p_password TEXT)
RETURNS INT AS $$
DECLARE
    v_id INT;
BEGIN
    IF trim(p_full_name) = '' OR trim(p_email) = '' THEN
        RAISE EXCEPTION 'Name and email are required';
    END IF;
    INSERT INTO users (full_name, email, phone, role)
    VALUES (trim(p_full_name), lower(trim(p_email)), p_phone, p_role)
    RETURNING user_id INTO v_id;

    IF p_role = 'trainer' THEN
        INSERT INTO trainers (user_id, specialization) VALUES (v_id, p_specialization);
    END IF;
    PERFORM create_login(v_id, p_username, p_password);
    RETURN v_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

REVOKE ALL ON FUNCTION create_login(INT, TEXT, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION register_user(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION create_login(INT, TEXT, TEXT) TO fittrack_admin;
GRANT EXECUTE ON FUNCTION register_user(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO fittrack_admin;

CREATE OR REPLACE FUNCTION check_class() RETURNS TRIGGER AS $$
DECLARE
    v_capacity INT;
BEGIN
    IF TG_OP = 'INSERT' AND NEW.starts_at <= now() THEN
        RAISE EXCEPTION 'A new class must start in the future';
    END IF;
    SELECT capacity INTO v_capacity FROM rooms WHERE room_id = NEW.room_id;
    IF NEW.max_participants > v_capacity THEN
        RAISE EXCEPTION 'This room holds only % people', v_capacity;
    END IF;
    IF NEW.max_participants < NEW.booked_count THEN
        RAISE EXCEPTION '% seats are already booked', NEW.booked_count;
    END IF;
    IF EXISTS (SELECT 1 FROM classes c
               WHERE c.room_id = NEW.room_id AND c.class_id <> NEW.class_id
                 AND c.starts_at < NEW.ends_at AND c.ends_at > NEW.starts_at) THEN
        RAISE EXCEPTION 'The room is already in use at this time';
    END IF;
    IF EXISTS (SELECT 1 FROM classes c
               WHERE c.trainer_id = NEW.trainer_id AND c.class_id <> NEW.class_id
                 AND c.starts_at < NEW.ends_at AND c.ends_at > NEW.starts_at) THEN
        RAISE EXCEPTION 'The trainer already has a class at this time';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_check_class ON classes;
CREATE TRIGGER trg_check_class
BEFORE INSERT OR UPDATE OF starts_at, ends_at, room_id, trainer_id, max_participants ON classes
FOR EACH ROW EXECUTE FUNCTION check_class();

CREATE OR REPLACE FUNCTION check_membership() RETURNS TRIGGER AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM memberships m
               WHERE m.user_id = NEW.user_id AND m.status IN ('pending', 'active')
                 AND m.start_date <= NEW.end_date AND m.end_date >= NEW.start_date) THEN
        RAISE EXCEPTION 'This member already has a membership for these dates';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_check_membership ON memberships;
CREATE TRIGGER trg_check_membership BEFORE INSERT ON memberships
FOR EACH ROW EXECUTE FUNCTION check_membership();

CREATE OR REPLACE FUNCTION check_status_change() RETURNS TRIGGER AS $$
BEGIN
    IF NEW.status = OLD.status THEN
        RETURN NEW;
    END IF;
    IF OLD.status = 'cancelled' THEN
        RAISE EXCEPTION 'A cancelled booking cannot be changed';
    END IF;
    IF NEW.status = 'cancelled' AND OLD.status <> 'booked' THEN
        RAISE EXCEPTION 'Attendance is already marked, so this booking cannot be cancelled';
    END IF;
    IF NEW.status IN ('attended', 'no_show')
       AND (SELECT starts_at FROM classes WHERE class_id = NEW.class_id) > now() THEN
        RAISE EXCEPTION 'Attendance can be marked only after the class starts';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_check_status_change ON bookings;
CREATE TRIGGER trg_check_status_change BEFORE UPDATE OF status ON bookings
FOR EACH ROW EXECUTE FUNCTION check_status_change();

CREATE OR REPLACE FUNCTION check_booking() RETURNS TRIGGER AS $$
DECLARE
    c classes%ROWTYPE;
    m memberships%ROWTYPE;
    max_week INT;
    week_count INT;
BEGIN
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
        WHERE b.user_id = NEW.user_id AND b.status <> 'cancelled'
          AND date_trunc('week', c2.starts_at) = date_trunc('week', c.starts_at);
        IF week_count >= max_week THEN
            RAISE EXCEPTION 'Weekly limit reached (% classes per week)', max_week;
        END IF;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

INSERT INTO classes (class_type_id, trainer_id, room_id, starts_at, ends_at, max_participants)
SELECT n.type_id, n.trainer_id, n.room_id, n.starts_at, n.starts_at + INTERVAL '1 hour', n.seats
FROM (
    SELECT 1 AS type_id, 1 AS trainer_id, 1 AS room_id,
           CURRENT_DATE + d + TIME '19:30' AS starts_at, 15 AS seats
    FROM generate_series(1, 14) AS d
    UNION ALL
    SELECT 2, 2, 2, CURRENT_DATE + d + TIME '07:30', 10
    FROM generate_series(1, 14) AS d
    UNION ALL
    SELECT 1, 1, 1, CURRENT_DATE + 2 + TIME '12:00', 1
) AS n
WHERE NOT EXISTS (SELECT 1 FROM classes c
                  WHERE (c.room_id = n.room_id OR c.trainer_id = n.trainer_id)
                    AND c.starts_at < n.starts_at + INTERVAL '1 hour'
                    AND c.ends_at > n.starts_at);

INSERT INTO bookings (user_id, class_id)
SELECT m.user_id, c.class_id
FROM classes c
JOIN memberships m       ON m.status = 'active'
                        AND c.starts_at::date BETWEEN m.start_date AND m.end_date
JOIN membership_plans p  ON p.plan_id = m.plan_id AND p.max_classes_per_week IS NULL
JOIN users u             ON u.user_id = m.user_id AND u.db_username IS NULL
WHERE c.starts_at = CURRENT_DATE + 2 + TIME '12:00'
  AND c.max_participants = 1 AND c.booked_count = 0
ORDER BY m.end_date DESC
LIMIT 1;

SELECT COUNT(*) AS upcoming_classes FROM classes WHERE starts_at > now();
