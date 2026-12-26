-- 1. Bakyt (active member) books the small CrossFit class -> WORKS
INSERT INTO bookings (user_id, class_id) VALUES (4, 1);

-- 2. Elina (membership expired) -> REFUSED
INSERT INTO bookings (user_id, class_id) VALUES (5, 1);

-- 3. Timur (membership not paid yet) -> REFUSED
INSERT INTO bookings (user_id, class_id) VALUES (6, 1);

-- 4. Nurlan is a trainer, not a member -> REFUSED
INSERT INTO bookings (user_id, class_id) VALUES (2, 1);

-- 5. Member 2 takes the last seat -> WORKS (class now 2 of 2)
INSERT INTO bookings (user_id, class_id) VALUES (8, 1);

-- 6. Member 5 tries -> REFUSED, class is full
INSERT INTO bookings (user_id, class_id) VALUES (11, 1);

-- 7. See the seat count -> booked_count = 2
SELECT class_id, booked_count, max_participants FROM classes WHERE class_id = 1;

-- 8. Bakyt cancels -> seat is freed automatically
SELECT cancel_booking(
  (SELECT booking_id FROM bookings WHERE user_id = 4 AND class_id = 1 AND status = 'booked'));

-- 9. Check again -> booked_count = 1
SELECT class_id, booked_count, max_participants FROM classes WHERE class_id = 1;

-- 10. Now Member 5 can book -> WORKS
INSERT INTO bookings (user_id, class_id) VALUES (11, 1);

-- 11. Booking a class from 2 weeks ago -> REFUSED
INSERT INTO bookings (user_id, class_id) VALUES (4, 3);

-- 12. Weekly limit: Bakyt's plan allows 3 classes a week
INSERT INTO bookings (user_id, class_id) VALUES (4, 19);  -- works
INSERT INTO bookings (user_id, class_id) VALUES (4, 20);  -- works
INSERT INTO bookings (user_id, class_id) VALUES (4, 21);  -- works
INSERT INTO bookings (user_id, class_id) VALUES (4, 22);  -- REFUSED, limit reached