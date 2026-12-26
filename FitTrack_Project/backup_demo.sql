-- Backup check: run on fit_track AND fit_track_restored.
-- Same numbers = the backup is complete.
SELECT (SELECT COUNT(*) FROM users)    AS users,
       (SELECT COUNT(*) FROM bookings) AS bookings,
       (SELECT COUNT(*) FROM payments) AS payments;