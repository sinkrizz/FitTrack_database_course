-- 1. View: how much each membership has paid and its payment status
CREATE OR REPLACE VIEW membership_status WITH (security_invoker = true) AS
SELECT m.membership_id, u.full_name, p.name AS plan,
       m.start_date, m.end_date, m.status,
       p.price,
       COALESCE(pay.paid, 0)           AS paid,
       p.price - COALESCE(pay.paid, 0) AS balance,
       CASE WHEN COALESCE(pay.paid, 0) = 0       THEN 'unpaid'
            WHEN COALESCE(pay.paid, 0) < p.price THEN 'partial'
            ELSE 'paid' END                       AS payment_status,
       GREATEST(m.end_date - CURRENT_DATE, 0)     AS days_left
FROM memberships m
JOIN users u            ON u.user_id = m.user_id
JOIN membership_plans p ON p.plan_id = m.plan_id
LEFT JOIN (SELECT membership_id, SUM(amount) AS paid
           FROM payments GROUP BY membership_id) pay
       ON pay.membership_id = m.membership_id;

-- 2. Every new payment: refuse overpayment, activate when fully paid
CREATE OR REPLACE FUNCTION process_payment() RETURNS TRIGGER AS $$
DECLARE
    v_price  NUMERIC;
    v_paid   NUMERIC;
    v_status VARCHAR;
BEGIN
    SELECT p.price, m.status INTO v_price, v_status
    FROM memberships m JOIN membership_plans p ON p.plan_id = m.plan_id
    WHERE m.membership_id = NEW.membership_id
    FOR UPDATE OF m;

    IF v_status IN ('expired', 'cancelled') THEN
        RAISE EXCEPTION 'Cannot pay for a % membership', v_status;
    END IF;

    SELECT SUM(amount) INTO v_paid FROM payments WHERE membership_id = NEW.membership_id;
    IF v_paid > v_price THEN
        RAISE EXCEPTION 'Overpayment: price is %, total paid would be %', v_price, v_paid;
    END IF;

    IF v_paid = v_price AND v_status = 'pending' THEN
        UPDATE memberships SET status = 'active' WHERE membership_id = NEW.membership_id;
        RAISE NOTICE 'Membership % is fully paid and now ACTIVE', NEW.membership_id;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

CREATE TRIGGER trg_process_payment AFTER INSERT ON payments
FOR EACH ROW EXECUTE FUNCTION process_payment();

-- 3. Nobody can activate an unpaid or already-ended membership by hand
CREATE OR REPLACE FUNCTION check_activation() RETURNS TRIGGER AS $$
DECLARE
    v_price NUMERIC;
    v_paid  NUMERIC;
BEGIN
    IF NEW.status = 'active' AND OLD.status <> 'active' THEN
        SELECT price INTO v_price FROM membership_plans WHERE plan_id = NEW.plan_id;
        SELECT COALESCE(SUM(amount), 0) INTO v_paid FROM payments
        WHERE membership_id = NEW.membership_id;
        IF v_paid < v_price THEN
            RAISE EXCEPTION 'Cannot activate: only % of % paid', v_paid, v_price;
        END IF;
        IF NEW.end_date < CURRENT_DATE THEN
            RAISE EXCEPTION 'Cannot activate: membership ended on %', NEW.end_date;
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

CREATE TRIGGER trg_check_activation BEFORE UPDATE OF status ON memberships
FOR EACH ROW EXECUTE FUNCTION check_activation();

-- 4. Mark memberships whose end date has passed as expired
CREATE OR REPLACE FUNCTION expire_memberships() RETURNS INT AS $$
DECLARE n INT;
BEGIN
    UPDATE memberships SET status = 'expired'
    WHERE status = 'active' AND end_date < CURRENT_DATE;
    GET DIAGNOSTICS n = ROW_COUNT;
    RETURN n;   -- how many were expired
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- 5. Access: only the admin runs expiry; members see only their own rows (RLS)
REVOKE ALL ON FUNCTION expire_memberships() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION expire_memberships() TO fittrack_admin;
GRANT SELECT ON membership_status TO fittrack_admin, fittrack_member;