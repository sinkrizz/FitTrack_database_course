CREATE TABLE payments (
    payment_id     SERIAL PRIMARY KEY,
    membership_id  INT NOT NULL REFERENCES memberships(membership_id),
    amount         NUMERIC(10,2) NOT NULL CHECK (amount > 0),
    paid_at        TIMESTAMP NOT NULL DEFAULT now(),
    method         VARCHAR(10) NOT NULL CHECK (method IN ('cash','card','transfer'))
);