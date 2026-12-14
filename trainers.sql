CREATE TABLE trainers (
    trainer_id      SERIAL PRIMARY KEY,
    user_id         INT NOT NULL UNIQUE REFERENCES users(user_id),
    specialization  VARCHAR(50) NOT NULL
); 