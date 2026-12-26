-- As member Bakyt
SET ROLE member_bakyt;
SELECT * FROM users;        
SELECT * FROM memberships;  
SELECT * FROM bookings;     
SELECT * FROM classes;      
INSERT INTO bookings (user_id, class_id) VALUES (5, 40);  
DELETE FROM classes;        
RESET ROLE;

-- As trainer Nurlan
SET ROLE trainer_nurlan;
SELECT * FROM bookings;     
SELECT * FROM payments;     
RESET ROLE;

-- As admin Aibek
SET ROLE admin_aibek;
SELECT COUNT(*) FROM users;     -- all 26
SELECT COUNT(*) FROM payments;  -- all 23
RESET ROLE;