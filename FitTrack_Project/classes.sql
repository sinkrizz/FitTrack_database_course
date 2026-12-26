CREATE TABLE classes (
    class_id          SERIAL PRIMARY KEY,
    class_type_id     INT NOT NULL REFERENCES class_types(class_type_id),
    trainer_id        INT NOT NULL REFERENCES trainers(trainer_id),
    room_id           INT NOT NULL REFERENCES rooms(room_id),
    starts_at         TIMESTAMP NOT NULL,
    ends_at           TIMESTAMP NOT NULL,
    max_participants  INT NOT NULL CHECK (max_participants > 0),
    booked_count      INT NOT NULL DEFAULT 0 CHECK (booked_count >= 0),
    CHECK (ends_at > starts_at),
    CHECK (booked_count <= max_participants)
);