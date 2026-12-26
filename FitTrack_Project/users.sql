CREATE TABLE users (
    user_id     SERIAL PRIMARY KEY,
    full_name   VARCHAR(100) NOT NULL,
    email       VARCHAR(100) NOT NULL UNIQUE,
    phone       VARCHAR(20),
    role        VARCHAR(10) NOT NULL CHECK (role IN ('admin','trainer','member')),
    created_at  TIMESTAMP NOT NULL DEFAULT now()
);