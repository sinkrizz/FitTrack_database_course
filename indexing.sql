-- I1. Indexes that already exist (PRIMARY KEY and UNIQUE create them automatically)
SELECT tablename, indexname, indexdef
FROM pg_indexes WHERE schemaname = 'public'
ORDER BY tablename;

-- I2. Our real data is small, so we make a BIG test table: 300 000 bookings
CREATE TABLE booking_log_test AS
SELECT g AS id,
       (random() * 1000)::int AS user_id,
       now() - (random() * 365) * INTERVAL '1 day' AS created_at,
       (ARRAY['booked','cancelled','attended'])[1 + (random() * 2)::int] AS status
FROM generate_series(1, 300000) AS g;
ANALYZE booking_log_test;

-- I3. WITHOUT an index: "Seq Scan" reads ALL 300 000 rows. Note "Execution Time".
EXPLAIN ANALYZE SELECT * FROM booking_log_test WHERE user_id = 42;

-- I4. Create an index on the column we search by
CREATE INDEX idx_test_user ON booking_log_test (user_id);

-- I5. WITH the index: "Index Scan" / "Bitmap Index Scan", many times faster
EXPLAIN ANALYZE SELECT * FROM booking_log_test WHERE user_id = 42;

-- I6. Same for a date range ("bookings of the last 7 days")
EXPLAIN ANALYZE SELECT COUNT(*) FROM booking_log_test
WHERE created_at > now() - INTERVAL '7 days';
CREATE INDEX idx_test_created ON booking_log_test (created_at);
EXPLAIN ANALYZE SELECT COUNT(*) FROM booking_log_test
WHERE created_at > now() - INTERVAL '7 days';

-- I7. The price of an index: it takes disk space and slows INSERT/UPDATE a bit
SELECT pg_size_pretty(pg_relation_size('booking_log_test')) AS table_size,
       pg_size_pretty(pg_relation_size('idx_test_user'))    AS index_size;

-- I8. Indexes for OUR project. PostgreSQL does NOT index foreign keys
--     automatically, so we add them where we search and join most often.
CREATE INDEX idx_bookings_user        ON bookings (user_id);      -- "my bookings"
CREATE INDEX idx_bookings_class       ON bookings (class_id);     -- participant list, seat count
CREATE INDEX idx_classes_starts       ON classes (starts_at);     -- schedule by date
CREATE INDEX idx_memberships_user     ON memberships (user_id, status); -- "active membership?" check
CREATE INDEX idx_payments_membership  ON payments (membership_id);      -- payment status

-- I9. Check a real query plan (small tables may still use Seq Scan, see tip below)
EXPLAIN ANALYZE
SELECT * FROM classes WHERE starts_at BETWEEN now() AND now() + INTERVAL '1 day';

-- I10. How often each index has been used
SELECT relname AS table_name, indexrelname AS index_name, idx_scan AS times_used
FROM pg_stat_user_indexes ORDER BY idx_scan DESC;

-- I11. Clean up the test table (its indexes are dropped with it)
DROP TABLE booking_log_test;