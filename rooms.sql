CREATE TABLE rooms (
    room_id   SERIAL PRIMARY KEY,
    name      VARCHAR(50) NOT NULL UNIQUE,
    capacity  INT NOT NULL CHECK (capacity > 0)
);