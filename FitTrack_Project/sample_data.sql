-- Staff and first members
INSERT INTO users (full_name, email, phone, role) VALUES
('Aibek Admin',    'admin@fittrack.kg',  '+996700000001', 'admin'),
('Nurlan Trainer', 'nurlan@fittrack.kg', '+996700000002', 'trainer'),
('Aida Trainer',   'aida@fittrack.kg',   '+996700000003', 'trainer'),
('Bakyt Member',   'bakyt@mail.kg',      '+996700000004', 'member'),
('Elina Member',   'elina@mail.kg',      '+996700000005', 'member'),
('Timur Member',   'timur@mail.kg',      '+996700000006', 'member');

INSERT INTO membership_plans (name, price, duration_days, max_classes_per_week) VALUES
('Monthly Basic',     2500, 30, 3),
('Monthly Unlimited', 4000, 30, NULL),
('Yearly Unlimited', 36000, 365, NULL);

INSERT INTO trainers (user_id, specialization) VALUES
(2, 'Strength'), (3, 'Yoga');

INSERT INTO rooms (name, capacity) VALUES
('Main Hall', 20), ('Yoga Studio', 10);

INSERT INTO class_types (name, description) VALUES
('CrossFit', 'High-intensity workout'),
('Yoga',     'Flexibility and breathing');

INSERT INTO memberships (user_id, plan_id, start_date, end_date, status) VALUES
(4, 1, CURRENT_DATE - 10, CURRENT_DATE + 20,  'active'),
(5, 2, CURRENT_DATE - 40, CURRENT_DATE - 10,  'expired'),
(6, 3, CURRENT_DATE,      CURRENT_DATE + 365, 'pending');

INSERT INTO payments (membership_id, amount, method) VALUES
(1, 2500, 'card'), (2, 4000, 'cash'), (3, 10000, 'transfer');

-- Small CrossFit class
INSERT INTO classes (class_type_id, trainer_id, room_id, starts_at, ends_at, max_participants) VALUES
(1, 1, 1, CURRENT_DATE + 1 + TIME '18:00', CURRENT_DATE + 1 + TIME '19:00', 2),
(2, 2, 2, CURRENT_DATE + 2 + TIME '09:00', CURRENT_DATE + 2 + TIME '10:00', 10);

-- 20 more members
INSERT INTO users (full_name, email, phone, role)
SELECT 'Member ' || g, 'member' || g || '@mail.kg',
       '+99670010' || lpad(g::text, 4, '0'), 'member'
FROM generate_series(1, 20) AS g;

INSERT INTO memberships (user_id, plan_id, start_date, end_date, status)
SELECT u.user_id, p.plan_id, s.start_date, s.start_date + p.duration_days,
       CASE WHEN s.start_date + p.duration_days < CURRENT_DATE
            THEN 'expired' ELSE 'active' END
FROM users u
CROSS JOIN LATERAL (SELECT 1 + (u.user_id % 3) AS plan_id) x
JOIN membership_plans p ON p.plan_id = x.plan_id
CROSS JOIN LATERAL (SELECT CURRENT_DATE - (u.user_id * 7 % 90) AS start_date) s
WHERE u.email LIKE 'member%@mail.kg';

INSERT INTO payments (membership_id, amount, method, paid_at)
SELECT m.membership_id, p.price,
       (ARRAY['cash','card','transfer'])[1 + m.membership_id % 3], m.start_date
FROM memberships m
JOIN membership_plans p ON p.plan_id = m.plan_id
JOIN users u ON u.user_id = m.user_id
WHERE u.email LIKE 'member%@mail.kg';

-- Daily classes, 2 weeks back to 2 weeks ahead
INSERT INTO classes (class_type_id, trainer_id, room_id, starts_at, ends_at, max_participants)
SELECT 1, 1, 1, CURRENT_DATE + d + TIME '19:30', CURRENT_DATE + d + TIME '20:30', 15
FROM generate_series(-14, 14) AS d
UNION ALL
SELECT 2, 2, 2, CURRENT_DATE + d + TIME '07:30', CURRENT_DATE + d + TIME '08:30', 10
FROM generate_series(-14, 14) AS d;  