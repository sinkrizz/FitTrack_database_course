\echo '== 1/5 Tables =='
\ir users.sql
\ir membership_plans.sql
\ir memberships.sql
\ir payments.sql
\ir trainers.sql
\ir rooms.sql
\ir class_types.sql
\ir classes.sql
\ir bookings.sql
\echo '== 2/5 Sample data =='
\ir sample_data.sql
\echo '== 3/5 Business rules and access control =='
\ir booking_rules.sql
\ir roles_access.sql
\ir payment_status.sql
\echo '== 4/5 Bookings history =='
\ir sample_bookings.sql
\echo '== 5/5 Indexes =='
CREATE INDEX IF NOT EXISTS idx_bookings_user       ON bookings (user_id);
CREATE INDEX IF NOT EXISTS idx_bookings_class      ON bookings (class_id);
CREATE INDEX IF NOT EXISTS idx_classes_starts      ON classes (starts_at);
CREATE INDEX IF NOT EXISTS idx_memberships_user    ON memberships (user_id, status);
CREATE INDEX IF NOT EXISTS idx_payments_membership ON payments (membership_id);
\ir website.sql
\echo '== FitTrack is ready =='