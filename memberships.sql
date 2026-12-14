CREATE TABLE memberships (
    membership_id  SERIAL PRIMARY KEY,
    user_id        INT NOT NULL REFERENCES users(user_id),
    plan_id        INT NOT NULL REFERENCES membership_plans(plan_id),
    start_date     DATE NOT NULL,
    end_date       DATE NOT NULL,
    status         VARCHAR(10) NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending','active','expired','cancelled')),
    CHECK (end_date > start_date)
);