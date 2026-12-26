ALTER TABLE users ADD COLUMN db_username VARCHAR(50) UNIQUE;

-- Three group roles
CREATE ROLE fittrack_admin NOLOGIN;
CREATE ROLE fittrack_trainer NOLOGIN;
CREATE ROLE fittrack_member NOLOGIN;

GRANT CONNECT ON DATABASE fit_track TO fittrack_admin, fittrack_trainer, fittrack_member;
GRANT USAGE ON SCHEMA public TO fittrack_admin, fittrack_trainer, fittrack_member;

-- What each role may do
GRANT ALL ON ALL TABLES IN SCHEMA public TO fittrack_admin;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO fittrack_admin;

GRANT SELECT ON users, trainers, classes, class_types, rooms, bookings TO fittrack_trainer;
GRANT UPDATE (status) ON bookings TO fittrack_trainer;

GRANT SELECT ON users, memberships, payments, membership_plans, trainers,
                classes, class_types, rooms, bookings TO fittrack_member;
GRANT INSERT (user_id, class_id) ON bookings TO fittrack_member;
GRANT UPDATE (status, cancelled_at) ON bookings TO fittrack_member;
GRANT USAGE ON SEQUENCE bookings_booking_id_seq TO fittrack_member;

-- booking rules run with owner rights so they can update seat counts
ALTER FUNCTION check_booking() SECURITY DEFINER;
ALTER FUNCTION update_seats() SECURITY DEFINER;

-- Row-level security: which ROWS each role sees
ALTER TABLE users       ENABLE ROW LEVEL SECURITY;
ALTER TABLE memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE payments    ENABLE ROW LEVEL SECURITY;
ALTER TABLE bookings    ENABLE ROW LEVEL SECURITY;

CREATE POLICY admin_all ON users       TO fittrack_admin USING (true) WITH CHECK (true);
CREATE POLICY admin_all ON memberships TO fittrack_admin USING (true) WITH CHECK (true);
CREATE POLICY admin_all ON payments    TO fittrack_admin USING (true) WITH CHECK (true);
CREATE POLICY admin_all ON bookings    TO fittrack_admin USING (true) WITH CHECK (true);

-- users: trainers see themselves and members; members see only themselves
CREATE POLICY trainer_read ON users FOR SELECT TO fittrack_trainer
    USING (db_username = current_user OR role = 'member');
CREATE POLICY member_read ON users FOR SELECT TO fittrack_member
    USING (db_username = current_user);

-- memberships and payments: members see only their own
CREATE POLICY member_read ON memberships FOR SELECT TO fittrack_member
    USING (user_id = (SELECT user_id FROM users WHERE db_username = current_user));
CREATE POLICY member_read ON payments FOR SELECT TO fittrack_member
    USING (membership_id IN (SELECT m.membership_id FROM memberships m
           JOIN users u ON u.user_id = m.user_id WHERE u.db_username = current_user));

-- bookings: trainers see and mark attendance only for their own classes
CREATE POLICY trainer_read ON bookings FOR SELECT TO fittrack_trainer
    USING (class_id IN (SELECT c.class_id FROM classes c
           JOIN trainers t ON t.trainer_id = c.trainer_id
           JOIN users u ON u.user_id = t.user_id WHERE u.db_username = current_user));
CREATE POLICY trainer_mark ON bookings FOR UPDATE TO fittrack_trainer
    USING (class_id IN (SELECT c.class_id FROM classes c
           JOIN trainers t ON t.trainer_id = c.trainer_id
           JOIN users u ON u.user_id = t.user_id WHERE u.db_username = current_user))
    WITH CHECK (status IN ('attended', 'no_show'));

-- bookings: members see, create and cancel only their own
CREATE POLICY member_read ON bookings FOR SELECT TO fittrack_member
    USING (user_id = (SELECT user_id FROM users WHERE db_username = current_user));
CREATE POLICY member_book ON bookings FOR INSERT TO fittrack_member
    WITH CHECK (user_id = (SELECT user_id FROM users WHERE db_username = current_user));
CREATE POLICY member_cancel ON bookings FOR UPDATE TO fittrack_member
    USING (user_id = (SELECT user_id FROM users WHERE db_username = current_user))
    WITH CHECK (status = 'cancelled');

-- Demo logins, all with password fittrack123
CREATE ROLE admin_aibek    LOGIN PASSWORD 'fittrack123' IN ROLE fittrack_admin;
CREATE ROLE trainer_nurlan LOGIN PASSWORD 'fittrack123' IN ROLE fittrack_trainer;
CREATE ROLE member_bakyt   LOGIN PASSWORD 'fittrack123' IN ROLE fittrack_member;
CREATE ROLE member_elina   LOGIN PASSWORD 'fittrack123' IN ROLE fittrack_member;

UPDATE users SET db_username = 'admin_aibek'    WHERE user_id = 1;
UPDATE users SET db_username = 'trainer_nurlan' WHERE user_id = 2;
UPDATE users SET db_username = 'member_bakyt'   WHERE user_id = 4;
UPDATE users SET db_username = 'member_elina'   WHERE user_id = 5;