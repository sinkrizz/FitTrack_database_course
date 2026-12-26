CREATE TABLE membership_plans (
    plan_id        SERIAL PRIMARY KEY,
    name           VARCHAR(50) NOT NULL UNIQUE,
    price          NUMERIC(10,2) NOT NULL CHECK (price > 0),
    duration_days  INT NOT NULL CHECK (duration_days > 0),
    max_classes_per_week  INT
);