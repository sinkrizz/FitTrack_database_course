CREATE TABLE bookings (
    booking_id   SERIAL PRIMARY KEY,
    user_id      INT NOT NULL REFERENCES users(user_id),
    class_id     INT NOT NULL REFERENCES classes(class_id),
    status       VARCHAR(10) NOT NULL DEFAULT 'booked'
                 CHECK (status IN ('booked','cancelled','attended','no_show')),
    booked_at    TIMESTAMP NOT NULL DEFAULT now(),
    cancelled_at TIMESTAMP
);

CREATE UNIQUE INDEX one_active_booking
    ON bookings (user_id, class_id) WHERE status = 'booked';