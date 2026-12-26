-- T1. Everyone's payment status (Timur, membership 3: partial, balance 26000)
SELECT * FROM membership_status ORDER BY membership_id;

-- T2. Overpayment is refused                      -- EXPECTED ERROR
INSERT INTO payments (membership_id, amount, method) VALUES (3, 30000, 'cash');

-- T3. Timur pays the rest -> becomes ACTIVE automatically
INSERT INTO payments (membership_id, amount, method) VALUES (3, 26000, 'card');
SELECT * FROM membership_status WHERE membership_id = 3;

-- T4. Cannot pay for an expired membership (Elina)  -- EXPECTED ERROR
INSERT INTO payments (membership_id, amount, method) VALUES (2, 100, 'cash');

-- T5. Cannot activate an unpaid membership by hand   -- EXPECTED ERROR
INSERT INTO memberships (user_id, plan_id, start_date, end_date)
VALUES (5, 1, CURRENT_DATE, CURRENT_DATE + 30);
UPDATE memberships SET status = 'active'
WHERE membership_id = (SELECT max(membership_id) FROM memberships);

-- T6. Automatic expiry, inside a transaction we undo afterwards
BEGIN;
UPDATE memberships SET end_date = CURRENT_DATE - 1 WHERE membership_id = 1;
SELECT expire_memberships() AS expired_now;
SELECT membership_id, status, end_date FROM memberships WHERE membership_id = 1;
ROLLBACK;

-- T7. Memberships ending within 7 days (to remind members)
SELECT full_name, plan, end_date, days_left
FROM membership_status
WHERE status = 'active' AND days_left <= 7
ORDER BY days_left;