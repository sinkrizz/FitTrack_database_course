-- T1. ATOMICITY: "all or nothing". ROLLBACK undoes every step.
BEGIN;
INSERT INTO users (full_name, email, phone, role)
VALUES ('Atomic Test', 'atomic@mail.kg', '+996700888888', 'member');
INSERT INTO memberships (user_id, plan_id, start_date, end_date)
VALUES ((SELECT user_id FROM users WHERE email = 'atomic@mail.kg'),
        2, CURRENT_DATE, CURRENT_DATE + 30);
ROLLBACK;
SELECT * FROM users WHERE email = 'atomic@mail.kg';

-- T2. If ONE step fails, ALL steps are undone.
DO $$
DECLARE v_user INT; v_mem INT;
BEGIN
    INSERT INTO users (full_name, email, phone, role)
    VALUES ('Fail Test', 'fail@mail.kg', '+996700777777', 'member')
    RETURNING user_id INTO v_user;
    INSERT INTO memberships (user_id, plan_id, start_date, end_date)
    VALUES (v_user, 2, CURRENT_DATE, CURRENT_DATE + 30)
    RETURNING membership_id INTO v_mem;
    RAISE NOTICE 'Steps 1-2 done (user %, membership %). Now step 3...', v_user, v_mem;
    INSERT INTO payments (membership_id, amount, method) VALUES (v_mem, 99999, 'cash');
END $$;
SELECT * FROM users WHERE email = 'fail@mail.kg';


-- T3. SAVEPOINT: undo only PART of a transaction.
BEGIN;
INSERT INTO users (full_name, email, phone, role)
VALUES ('Savepoint Test', 'savepoint@mail.kg', '+996700666666', 'member');
SAVEPOINT before_payment;
INSERT INTO payments (membership_id, amount, method) VALUES (1, 99999, 'cash'); 
ROLLBACK TO SAVEPOINT before_payment;
SELECT * FROM users WHERE email = 'savepoint@mail.kg';  
ROLLBACK;                                               


-- T4. CONSISTENCY: the database never accepts data that breaks the rules.
UPDATE classes SET booked_count = max_participants + 1 WHERE class_id = 3;     
INSERT INTO memberships (user_id, plan_id, start_date, end_date)
VALUES (4, 1, CURRENT_DATE, CURRENT_DATE - 5);                                 
INSERT INTO memberships (user_id, plan_id, start_date, end_date)
VALUES (99999, 1, CURRENT_DATE, CURRENT_DATE + 30);                            


-- T5. ISOLATION: two people want the LAST seat at the same moment.
INSERT INTO classes (class_type_id, trainer_id, room_id, starts_at, ends_at, max_participants)
VALUES (1, 1, 1, CURRENT_DATE + 3 + TIME '13:00', CURRENT_DATE + 3 + TIME '14:00', 1);

BEGIN;
INSERT INTO bookings (user_id, class_id)
VALUES (8, (SELECT class_id FROM classes WHERE starts_at = CURRENT_DATE + 3 + TIME '13:00'));

COMMIT;

SELECT pg_current_wal_lsn();
SELECT b.user_id, b.status, c.starts_at
FROM bookings b JOIN classes c ON c.class_id = b.class_id
WHERE c.starts_at = CURRENT_DATE + 3 + TIME '13:00';


-- T7. ISOLATION LEVELS
SHOW transaction_isolation;          

BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT max_participants FROM classes WHERE starts_at = CURRENT_DATE + 3 + TIME '13:00';  
SELECT max_participants FROM classes WHERE starts_at = CURRENT_DATE + 3 + TIME '13:00';
COMMIT;
SELECT max_participants FROM classes WHERE starts_at = CURRENT_DATE + 3 + TIME '13:00';  


DELETE FROM bookings WHERE class_id = (SELECT class_id FROM classes WHERE starts_at = CURRENT_DATE + 3 + TIME '13:00');
DELETE FROM classes  WHERE starts_at = CURRENT_DATE + 3 + TIME '13:00';