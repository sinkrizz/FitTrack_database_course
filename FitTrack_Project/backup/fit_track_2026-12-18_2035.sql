--
-- PostgreSQL database dump
--

\restrict 0UEGVTMGnZI7xIAVN9HZM5pG7qKX72WU3cDPbGoNhEfsDZjUsyY3vHEY8TmVUi6

-- Dumped from database version 18.6
-- Dumped by pg_dump version 18.6

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: cancel_booking(integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.cancel_booking(p_booking_id integer) RETURNS void
    LANGUAGE plpgsql
    AS $$
DECLARE
    b bookings%ROWTYPE;
    class_start TIMESTAMP;
BEGIN
    SELECT * INTO b FROM bookings WHERE booking_id = p_booking_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Booking % not found', p_booking_id;
    END IF;
    IF b.status <> 'booked' THEN
        RAISE EXCEPTION 'Booking is already %', b.status;
    END IF;
    SELECT starts_at INTO class_start FROM classes WHERE class_id = b.class_id;
    IF class_start - now() < INTERVAL '2 hours' THEN
        RAISE EXCEPTION 'Too late to cancel: less than 2 hours before the class';
    END IF;
    UPDATE bookings SET status = 'cancelled', cancelled_at = now()
    WHERE booking_id = p_booking_id;
END;
$$;


ALTER FUNCTION public.cancel_booking(p_booking_id integer) OWNER TO postgres;

--
-- Name: check_activation(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.check_activation() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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
$$;


ALTER FUNCTION public.check_activation() OWNER TO postgres;

--
-- Name: check_booking(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.check_booking() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    AS $$
DECLARE
    c classes%ROWTYPE;
    m memberships%ROWTYPE;
    max_week INT;
    week_count INT;
BEGIN
    -- lock the class row so two people can't take the last seat at once
    SELECT * INTO c FROM classes WHERE class_id = NEW.class_id FOR UPDATE;

    IF c.starts_at <= now() THEN
        RAISE EXCEPTION 'Cannot book a class that has already started';
    END IF;

    IF (SELECT role FROM users WHERE user_id = NEW.user_id) <> 'member' THEN
        RAISE EXCEPTION 'Only members can book classes';
    END IF;

    SELECT * INTO m FROM memberships
    WHERE user_id = NEW.user_id AND status = 'active'
      AND c.starts_at::date BETWEEN start_date AND end_date
    ORDER BY end_date DESC LIMIT 1;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No active, paid membership on the class date';
    END IF;

    IF c.booked_count >= c.max_participants THEN
        RAISE EXCEPTION 'Class is full (% of % seats taken)', c.booked_count, c.max_participants;
    END IF;

    IF EXISTS (SELECT 1 FROM bookings b JOIN classes c2 ON c2.class_id = b.class_id
               WHERE b.user_id = NEW.user_id AND b.status = 'booked'
                 AND c2.starts_at < c.ends_at AND c2.ends_at > c.starts_at) THEN
        RAISE EXCEPTION 'You already have a class at this time';
    END IF;

    SELECT max_classes_per_week INTO max_week FROM membership_plans WHERE plan_id = m.plan_id;
    IF max_week IS NOT NULL THEN
        SELECT COUNT(*) INTO week_count FROM bookings b JOIN classes c2 ON c2.class_id = b.class_id
        WHERE b.user_id = NEW.user_id AND b.status = 'booked'
          AND date_trunc('week', c2.starts_at) = date_trunc('week', c.starts_at);
        IF week_count >= max_week THEN
            RAISE EXCEPTION 'Weekly limit reached (% classes per week)', max_week;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.check_booking() OWNER TO postgres;

--
-- Name: expire_memberships(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.expire_memberships() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE n INT;
BEGIN
    UPDATE memberships SET status = 'expired'
    WHERE status = 'active' AND end_date < CURRENT_DATE;
    GET DIAGNOSTICS n = ROW_COUNT;
    RETURN n;   -- how many were expired
END;
$$;


ALTER FUNCTION public.expire_memberships() OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: users; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.users (
    user_id integer NOT NULL,
    full_name character varying(100) NOT NULL,
    email character varying(100) NOT NULL,
    phone character varying(20),
    role character varying(10) NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    db_username character varying(50),
    CONSTRAINT users_role_check CHECK (((role)::text = ANY ((ARRAY['admin'::character varying, 'trainer'::character varying, 'member'::character varying])::text[])))
);


ALTER TABLE public.users OWNER TO postgres;

--
-- Name: find_member_safe(text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.find_member_safe(p_email text) RETURNS SETOF public.users
    LANGUAGE plpgsql
    AS $$
BEGIN
    RETURN QUERY SELECT * FROM users WHERE email = p_email;
END;
$$;


ALTER FUNCTION public.find_member_safe(p_email text) OWNER TO postgres;

--
-- Name: find_member_safe2(text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.find_member_safe2(p_email text) RETURNS SETOF public.users
    LANGUAGE plpgsql
    AS $_$
BEGIN
    RETURN QUERY EXECUTE 'SELECT * FROM users WHERE email = $1' USING p_email;
END;
$_$;


ALTER FUNCTION public.find_member_safe2(p_email text) OWNER TO postgres;

--
-- Name: process_payment(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.process_payment() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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
$$;


ALTER FUNCTION public.process_payment() OWNER TO postgres;

--
-- Name: update_seats(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.update_seats() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    AS $$
BEGIN
    IF TG_OP = 'INSERT' AND NEW.status = 'booked' THEN
        UPDATE classes SET booked_count = booked_count + 1 WHERE class_id = NEW.class_id;
    ELSIF TG_OP = 'UPDATE' AND OLD.status = 'booked' AND NEW.status = 'cancelled' THEN
        UPDATE classes SET booked_count = booked_count - 1 WHERE class_id = NEW.class_id;
    END IF;
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.update_seats() OWNER TO postgres;

--
-- Name: bookings; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.bookings (
    booking_id integer NOT NULL,
    user_id integer NOT NULL,
    class_id integer NOT NULL,
    status character varying(10) DEFAULT 'booked'::character varying NOT NULL,
    booked_at timestamp without time zone DEFAULT now() NOT NULL,
    cancelled_at timestamp without time zone,
    CONSTRAINT bookings_status_check CHECK (((status)::text = ANY ((ARRAY['booked'::character varying, 'cancelled'::character varying, 'attended'::character varying, 'no_show'::character varying])::text[])))
);


ALTER TABLE public.bookings OWNER TO postgres;

--
-- Name: bookings_booking_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.bookings_booking_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.bookings_booking_id_seq OWNER TO postgres;

--
-- Name: bookings_booking_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.bookings_booking_id_seq OWNED BY public.bookings.booking_id;


--
-- Name: class_types; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.class_types (
    class_type_id integer NOT NULL,
    name character varying(50) NOT NULL,
    description text
);


ALTER TABLE public.class_types OWNER TO postgres;

--
-- Name: class_types_class_type_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.class_types_class_type_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.class_types_class_type_id_seq OWNER TO postgres;

--
-- Name: class_types_class_type_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.class_types_class_type_id_seq OWNED BY public.class_types.class_type_id;


--
-- Name: classes; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.classes (
    class_id integer NOT NULL,
    class_type_id integer NOT NULL,
    trainer_id integer NOT NULL,
    room_id integer NOT NULL,
    starts_at timestamp without time zone NOT NULL,
    ends_at timestamp without time zone NOT NULL,
    max_participants integer NOT NULL,
    booked_count integer DEFAULT 0 NOT NULL,
    CONSTRAINT classes_booked_count_check CHECK ((booked_count >= 0)),
    CONSTRAINT classes_check CHECK ((ends_at > starts_at)),
    CONSTRAINT classes_check1 CHECK ((booked_count <= max_participants)),
    CONSTRAINT classes_max_participants_check CHECK ((max_participants > 0))
);


ALTER TABLE public.classes OWNER TO postgres;

--
-- Name: classes_class_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.classes_class_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.classes_class_id_seq OWNER TO postgres;

--
-- Name: classes_class_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.classes_class_id_seq OWNED BY public.classes.class_id;


--
-- Name: membership_plans; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.membership_plans (
    plan_id integer NOT NULL,
    name character varying(50) NOT NULL,
    price numeric(10,2) NOT NULL,
    duration_days integer NOT NULL,
    max_classes_per_week integer,
    CONSTRAINT membership_plans_duration_days_check CHECK ((duration_days > 0)),
    CONSTRAINT membership_plans_price_check CHECK ((price > (0)::numeric))
);


ALTER TABLE public.membership_plans OWNER TO postgres;

--
-- Name: membership_plans_plan_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.membership_plans_plan_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.membership_plans_plan_id_seq OWNER TO postgres;

--
-- Name: membership_plans_plan_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.membership_plans_plan_id_seq OWNED BY public.membership_plans.plan_id;


--
-- Name: memberships; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.memberships (
    membership_id integer NOT NULL,
    user_id integer NOT NULL,
    plan_id integer NOT NULL,
    start_date date NOT NULL,
    end_date date NOT NULL,
    status character varying(10) DEFAULT 'pending'::character varying NOT NULL,
    CONSTRAINT memberships_check CHECK ((end_date > start_date)),
    CONSTRAINT memberships_status_check CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'active'::character varying, 'expired'::character varying, 'cancelled'::character varying])::text[])))
);


ALTER TABLE public.memberships OWNER TO postgres;

--
-- Name: payments; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.payments (
    payment_id integer NOT NULL,
    membership_id integer NOT NULL,
    amount numeric(10,2) NOT NULL,
    paid_at timestamp without time zone DEFAULT now() NOT NULL,
    method character varying(10) NOT NULL,
    CONSTRAINT payments_amount_check CHECK ((amount > (0)::numeric)),
    CONSTRAINT payments_method_check CHECK (((method)::text = ANY ((ARRAY['cash'::character varying, 'card'::character varying, 'transfer'::character varying])::text[])))
);


ALTER TABLE public.payments OWNER TO postgres;

--
-- Name: membership_status; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.membership_status WITH (security_invoker='true') AS
 SELECT m.membership_id,
    u.full_name,
    p.name AS plan,
    m.start_date,
    m.end_date,
    m.status,
    p.price,
    COALESCE(pay.paid, (0)::numeric) AS paid,
    (p.price - COALESCE(pay.paid, (0)::numeric)) AS balance,
        CASE
            WHEN (COALESCE(pay.paid, (0)::numeric) = (0)::numeric) THEN 'unpaid'::text
            WHEN (COALESCE(pay.paid, (0)::numeric) < p.price) THEN 'partial'::text
            ELSE 'paid'::text
        END AS payment_status,
    GREATEST((m.end_date - CURRENT_DATE), 0) AS days_left
   FROM (((public.memberships m
     JOIN public.users u ON ((u.user_id = m.user_id)))
     JOIN public.membership_plans p ON ((p.plan_id = m.plan_id)))
     LEFT JOIN ( SELECT payments.membership_id,
            sum(payments.amount) AS paid
           FROM public.payments
          GROUP BY payments.membership_id) pay ON ((pay.membership_id = m.membership_id)));


ALTER VIEW public.membership_status OWNER TO postgres;

--
-- Name: memberships_membership_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.memberships_membership_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.memberships_membership_id_seq OWNER TO postgres;

--
-- Name: memberships_membership_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.memberships_membership_id_seq OWNED BY public.memberships.membership_id;


--
-- Name: payments_payment_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.payments_payment_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.payments_payment_id_seq OWNER TO postgres;

--
-- Name: payments_payment_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.payments_payment_id_seq OWNED BY public.payments.payment_id;


--
-- Name: rooms; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.rooms (
    room_id integer NOT NULL,
    name character varying(50) NOT NULL,
    capacity integer NOT NULL,
    CONSTRAINT rooms_capacity_check CHECK ((capacity > 0))
);


ALTER TABLE public.rooms OWNER TO postgres;

--
-- Name: rooms_room_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.rooms_room_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.rooms_room_id_seq OWNER TO postgres;

--
-- Name: rooms_room_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.rooms_room_id_seq OWNED BY public.rooms.room_id;


--
-- Name: trainers; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.trainers (
    trainer_id integer NOT NULL,
    user_id integer NOT NULL,
    specialization character varying(50) NOT NULL
);


ALTER TABLE public.trainers OWNER TO postgres;

--
-- Name: trainers_trainer_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.trainers_trainer_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.trainers_trainer_id_seq OWNER TO postgres;

--
-- Name: trainers_trainer_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.trainers_trainer_id_seq OWNED BY public.trainers.trainer_id;


--
-- Name: users_user_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.users_user_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.users_user_id_seq OWNER TO postgres;

--
-- Name: users_user_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.users_user_id_seq OWNED BY public.users.user_id;


--
-- Name: bookings booking_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bookings ALTER COLUMN booking_id SET DEFAULT nextval('public.bookings_booking_id_seq'::regclass);


--
-- Name: class_types class_type_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.class_types ALTER COLUMN class_type_id SET DEFAULT nextval('public.class_types_class_type_id_seq'::regclass);


--
-- Name: classes class_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.classes ALTER COLUMN class_id SET DEFAULT nextval('public.classes_class_id_seq'::regclass);


--
-- Name: membership_plans plan_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.membership_plans ALTER COLUMN plan_id SET DEFAULT nextval('public.membership_plans_plan_id_seq'::regclass);


--
-- Name: memberships membership_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.memberships ALTER COLUMN membership_id SET DEFAULT nextval('public.memberships_membership_id_seq'::regclass);


--
-- Name: payments payment_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payments ALTER COLUMN payment_id SET DEFAULT nextval('public.payments_payment_id_seq'::regclass);


--
-- Name: rooms room_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.rooms ALTER COLUMN room_id SET DEFAULT nextval('public.rooms_room_id_seq'::regclass);


--
-- Name: trainers trainer_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.trainers ALTER COLUMN trainer_id SET DEFAULT nextval('public.trainers_trainer_id_seq'::regclass);


--
-- Name: users user_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users ALTER COLUMN user_id SET DEFAULT nextval('public.users_user_id_seq'::regclass);


--
-- Data for Name: bookings; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.bookings (booking_id, user_id, class_id, status, booked_at, cancelled_at) FROM stdin;
5	8	1	booked	2026-12-14 18:59:46.757423	\N
1	4	1	cancelled	2026-12-14 18:57:43.900409	2026-12-14 19:00:00.073701
7	11	1	booked	2026-12-14 19:00:07.775777	\N
15	6	6	attended	2026-12-02 19:30:00	\N
16	6	10	attended	2026-12-06 19:30:00	\N
17	6	14	attended	2026-12-10 19:30:00	\N
18	6	34	attended	2026-12-01 07:30:00	\N
19	6	38	attended	2026-12-05 07:30:00	\N
20	6	42	attended	2026-12-09 07:30:00	\N
21	6	46	no_show	2026-12-13 07:30:00	\N
22	7	5	attended	2026-12-01 19:30:00	\N
23	7	9	attended	2026-12-05 19:30:00	\N
24	7	13	attended	2026-12-09 19:30:00	\N
25	7	33	attended	2026-11-30 07:30:00	\N
26	7	37	attended	2026-12-04 07:30:00	\N
27	7	41	attended	2026-12-08 07:30:00	\N
28	7	45	attended	2026-12-12 07:30:00	\N
29	8	4	attended	2026-11-30 19:30:00	\N
30	8	8	no_show	2026-12-04 19:30:00	\N
31	8	12	no_show	2026-12-08 19:30:00	\N
32	8	16	attended	2026-12-12 19:30:00	\N
33	8	32	attended	2026-11-29 07:30:00	\N
34	8	36	attended	2026-12-03 07:30:00	\N
35	8	40	attended	2026-12-07 07:30:00	\N
36	8	44	attended	2026-12-11 07:30:00	\N
37	9	3	attended	2026-11-29 19:30:00	\N
38	9	7	attended	2026-12-03 19:30:00	\N
39	9	11	attended	2026-12-07 19:30:00	\N
40	9	15	attended	2026-12-11 19:30:00	\N
41	9	35	attended	2026-12-02 07:30:00	\N
42	9	39	attended	2026-12-06 07:30:00	\N
43	9	43	attended	2026-12-10 07:30:00	\N
44	10	6	attended	2026-12-02 19:30:00	\N
45	10	10	no_show	2026-12-06 19:30:00	\N
46	10	14	attended	2026-12-10 19:30:00	\N
47	10	34	attended	2026-12-01 07:30:00	\N
48	10	38	no_show	2026-12-05 07:30:00	\N
49	10	42	attended	2026-12-09 07:30:00	\N
50	10	46	attended	2026-12-13 07:30:00	\N
51	11	5	attended	2026-12-01 19:30:00	\N
52	11	9	attended	2026-12-05 19:30:00	\N
53	11	13	attended	2026-12-09 19:30:00	\N
54	11	33	attended	2026-11-30 07:30:00	\N
55	11	37	attended	2026-12-04 07:30:00	\N
56	11	41	no_show	2026-12-08 07:30:00	\N
57	11	45	attended	2026-12-12 07:30:00	\N
58	12	4	attended	2026-11-30 19:30:00	\N
59	12	8	attended	2026-12-04 19:30:00	\N
60	12	12	attended	2026-12-08 19:30:00	\N
61	12	16	attended	2026-12-12 19:30:00	\N
62	12	32	attended	2026-11-29 07:30:00	\N
63	12	36	attended	2026-12-03 07:30:00	\N
64	12	40	attended	2026-12-07 07:30:00	\N
65	12	44	attended	2026-12-11 07:30:00	\N
66	13	3	no_show	2026-11-29 19:30:00	\N
67	13	7	attended	2026-12-03 19:30:00	\N
68	13	11	attended	2026-12-07 19:30:00	\N
69	13	15	attended	2026-12-11 19:30:00	\N
70	13	35	attended	2026-12-02 07:30:00	\N
71	13	39	no_show	2026-12-06 07:30:00	\N
72	13	43	attended	2026-12-10 07:30:00	\N
73	14	6	attended	2026-12-02 19:30:00	\N
74	14	10	attended	2026-12-06 19:30:00	\N
75	14	14	attended	2026-12-10 19:30:00	\N
76	14	34	attended	2026-12-01 07:30:00	\N
77	14	38	no_show	2026-12-05 07:30:00	\N
78	14	42	attended	2026-12-09 07:30:00	\N
79	14	46	attended	2026-12-13 07:30:00	\N
80	15	5	attended	2026-12-01 19:30:00	\N
81	15	9	attended	2026-12-05 19:30:00	\N
82	15	13	no_show	2026-12-09 19:30:00	\N
83	15	33	no_show	2026-11-30 07:30:00	\N
84	15	37	attended	2026-12-04 07:30:00	\N
85	15	41	attended	2026-12-08 07:30:00	\N
86	15	45	attended	2026-12-12 07:30:00	\N
87	16	4	attended	2026-11-30 19:30:00	\N
88	16	8	no_show	2026-12-04 19:30:00	\N
89	16	12	attended	2026-12-08 19:30:00	\N
90	16	16	no_show	2026-12-12 19:30:00	\N
91	16	32	attended	2026-11-29 07:30:00	\N
92	16	36	attended	2026-12-03 07:30:00	\N
93	16	40	attended	2026-12-07 07:30:00	\N
94	16	44	no_show	2026-12-11 07:30:00	\N
95	17	3	attended	2026-11-29 19:30:00	\N
96	17	7	attended	2026-12-03 19:30:00	\N
97	17	11	attended	2026-12-07 19:30:00	\N
98	17	15	attended	2026-12-11 19:30:00	\N
99	17	35	attended	2026-12-02 07:30:00	\N
100	17	39	attended	2026-12-06 07:30:00	\N
101	17	43	attended	2026-12-10 07:30:00	\N
102	18	6	attended	2026-12-02 19:30:00	\N
103	18	10	attended	2026-12-06 19:30:00	\N
104	18	14	attended	2026-12-10 19:30:00	\N
105	18	34	no_show	2026-12-01 07:30:00	\N
106	18	38	attended	2026-12-05 07:30:00	\N
107	18	42	attended	2026-12-09 07:30:00	\N
108	18	46	attended	2026-12-13 07:30:00	\N
109	19	5	attended	2026-12-01 19:30:00	\N
110	19	9	attended	2026-12-05 19:30:00	\N
111	19	13	attended	2026-12-09 19:30:00	\N
112	19	33	attended	2026-11-30 07:30:00	\N
113	19	37	no_show	2026-12-04 07:30:00	\N
114	19	41	attended	2026-12-08 07:30:00	\N
115	19	45	attended	2026-12-12 07:30:00	\N
116	20	4	attended	2026-11-30 19:30:00	\N
117	20	8	attended	2026-12-04 19:30:00	\N
118	20	12	attended	2026-12-08 19:30:00	\N
119	20	16	no_show	2026-12-12 19:30:00	\N
120	20	32	attended	2026-11-29 07:30:00	\N
121	20	36	attended	2026-12-03 07:30:00	\N
122	20	40	attended	2026-12-07 07:30:00	\N
123	20	44	attended	2026-12-11 07:30:00	\N
124	21	3	attended	2026-11-29 19:30:00	\N
125	21	7	attended	2026-12-03 19:30:00	\N
126	21	11	attended	2026-12-07 19:30:00	\N
127	21	15	attended	2026-12-11 19:30:00	\N
128	21	35	attended	2026-12-02 07:30:00	\N
129	21	39	attended	2026-12-06 07:30:00	\N
130	21	43	no_show	2026-12-10 07:30:00	\N
131	22	6	attended	2026-12-02 19:30:00	\N
132	22	10	attended	2026-12-06 19:30:00	\N
133	22	14	attended	2026-12-10 19:30:00	\N
134	22	34	attended	2026-12-01 07:30:00	\N
135	22	38	attended	2026-12-05 07:30:00	\N
136	22	42	attended	2026-12-09 07:30:00	\N
137	22	46	attended	2026-12-13 07:30:00	\N
138	23	5	attended	2026-12-01 19:30:00	\N
139	23	9	attended	2026-12-05 19:30:00	\N
140	23	13	no_show	2026-12-09 19:30:00	\N
141	23	33	no_show	2026-11-30 07:30:00	\N
142	23	37	attended	2026-12-04 07:30:00	\N
143	23	41	attended	2026-12-08 07:30:00	\N
144	23	45	attended	2026-12-12 07:30:00	\N
145	24	4	attended	2026-11-30 19:30:00	\N
146	24	8	attended	2026-12-04 19:30:00	\N
147	24	12	attended	2026-12-08 19:30:00	\N
148	24	16	no_show	2026-12-12 19:30:00	\N
149	24	32	attended	2026-11-29 07:30:00	\N
150	24	36	attended	2026-12-03 07:30:00	\N
151	24	40	attended	2026-12-07 07:30:00	\N
152	24	44	attended	2026-12-11 07:30:00	\N
153	25	3	attended	2026-11-29 19:30:00	\N
154	25	7	attended	2026-12-03 19:30:00	\N
155	25	11	attended	2026-12-07 19:30:00	\N
156	25	15	attended	2026-12-11 19:30:00	\N
157	25	35	attended	2026-12-02 07:30:00	\N
158	25	39	attended	2026-12-06 07:30:00	\N
159	25	43	attended	2026-12-10 07:30:00	\N
160	26	6	attended	2026-12-02 19:30:00	\N
161	26	10	no_show	2026-12-06 19:30:00	\N
162	26	14	attended	2026-12-10 19:30:00	\N
163	26	34	attended	2026-12-01 07:30:00	\N
164	26	38	attended	2026-12-05 07:30:00	\N
165	26	42	attended	2026-12-09 07:30:00	\N
166	26	46	no_show	2026-12-13 07:30:00	\N
167	4	4	attended	2026-11-30 19:30:00	\N
168	4	8	attended	2026-12-04 19:30:00	\N
169	4	12	attended	2026-12-08 19:30:00	\N
170	4	16	attended	2026-12-12 19:30:00	\N
171	4	32	no_show	2026-11-29 07:30:00	\N
172	4	36	attended	2026-12-03 07:30:00	\N
173	4	40	attended	2026-12-07 07:30:00	\N
174	4	44	attended	2026-12-11 07:30:00	\N
175	5	3	attended	2026-11-29 19:30:00	\N
176	5	7	attended	2026-12-03 19:30:00	\N
177	5	11	attended	2026-12-07 19:30:00	\N
178	5	15	attended	2026-12-11 19:30:00	\N
179	5	35	no_show	2026-12-02 07:30:00	\N
180	5	39	attended	2026-12-06 07:30:00	\N
181	5	43	attended	2026-12-10 07:30:00	\N
182	6	2	attended	2026-12-15 09:00:00	\N
183	6	18	attended	2026-12-14 19:30:00	\N
184	6	46	attended	2026-12-13 07:30:00	\N
185	6	50	attended	2026-12-17 07:30:00	\N
186	8	4	attended	2026-11-30 19:30:00	\N
187	8	8	attended	2026-12-04 19:30:00	\N
188	8	12	no_show	2026-12-08 19:30:00	\N
189	8	16	attended	2026-12-12 19:30:00	\N
190	8	20	attended	2026-12-16 19:30:00	\N
191	8	32	no_show	2026-11-29 07:30:00	\N
192	8	36	attended	2026-12-03 07:30:00	\N
193	8	40	attended	2026-12-07 07:30:00	\N
194	8	44	attended	2026-12-11 07:30:00	\N
195	8	48	attended	2026-12-15 07:30:00	\N
196	11	5	attended	2026-12-01 19:30:00	\N
197	11	9	no_show	2026-12-05 19:30:00	\N
198	11	13	attended	2026-12-09 19:30:00	\N
199	11	17	attended	2026-12-13 19:30:00	\N
200	11	33	attended	2026-11-30 07:30:00	\N
201	11	37	attended	2026-12-04 07:30:00	\N
202	11	41	attended	2026-12-08 07:30:00	\N
203	11	45	attended	2026-12-12 07:30:00	\N
204	11	49	no_show	2026-12-16 07:30:00	\N
205	13	19	attended	2026-12-15 19:30:00	\N
206	13	47	no_show	2026-12-14 07:30:00	\N
207	14	2	attended	2026-12-15 09:00:00	\N
208	14	10	attended	2026-12-06 19:30:00	\N
209	14	14	attended	2026-12-10 19:30:00	\N
210	14	18	attended	2026-12-14 19:30:00	\N
211	14	38	attended	2026-12-05 07:30:00	\N
212	14	42	attended	2026-12-09 07:30:00	\N
213	14	46	no_show	2026-12-13 07:30:00	\N
214	14	50	attended	2026-12-17 07:30:00	\N
215	15	5	no_show	2026-12-01 19:30:00	\N
216	15	9	attended	2026-12-05 19:30:00	\N
217	15	13	attended	2026-12-09 19:30:00	\N
218	15	17	attended	2026-12-13 19:30:00	\N
219	15	33	attended	2026-11-30 07:30:00	\N
220	15	37	attended	2026-12-04 07:30:00	\N
221	15	41	attended	2026-12-08 07:30:00	\N
222	15	45	no_show	2026-12-12 07:30:00	\N
223	15	49	attended	2026-12-16 07:30:00	\N
224	16	4	no_show	2026-11-30 19:30:00	\N
225	16	8	attended	2026-12-04 19:30:00	\N
226	16	12	attended	2026-12-08 19:30:00	\N
227	16	16	attended	2026-12-12 19:30:00	\N
228	16	20	attended	2026-12-16 19:30:00	\N
229	16	32	attended	2026-11-29 07:30:00	\N
230	16	36	attended	2026-12-03 07:30:00	\N
231	16	40	attended	2026-12-07 07:30:00	\N
232	16	44	no_show	2026-12-11 07:30:00	\N
233	16	48	attended	2026-12-15 07:30:00	\N
234	17	3	no_show	2026-11-29 19:30:00	\N
235	17	7	attended	2026-12-03 19:30:00	\N
236	17	11	attended	2026-12-07 19:30:00	\N
237	17	15	attended	2026-12-11 19:30:00	\N
238	17	19	attended	2026-12-15 19:30:00	\N
239	17	35	attended	2026-12-02 07:30:00	\N
240	17	39	attended	2026-12-06 07:30:00	\N
241	17	43	no_show	2026-12-10 07:30:00	\N
242	17	47	attended	2026-12-14 07:30:00	\N
243	18	6	attended	2026-12-02 19:30:00	\N
244	18	10	attended	2026-12-06 19:30:00	\N
245	18	34	attended	2026-12-01 07:30:00	\N
246	18	38	attended	2026-12-05 07:30:00	\N
247	19	33	attended	2026-11-30 07:30:00	\N
248	20	4	attended	2026-11-30 19:30:00	\N
249	20	8	attended	2026-12-04 19:30:00	\N
250	20	12	attended	2026-12-08 19:30:00	\N
251	20	16	attended	2026-12-12 19:30:00	\N
252	20	20	no_show	2026-12-16 19:30:00	\N
253	20	32	attended	2026-11-29 07:30:00	\N
254	20	36	attended	2026-12-03 07:30:00	\N
255	20	40	no_show	2026-12-07 07:30:00	\N
256	20	44	attended	2026-12-11 07:30:00	\N
257	20	48	attended	2026-12-15 07:30:00	\N
258	23	5	attended	2026-12-01 19:30:00	\N
259	23	9	attended	2026-12-05 19:30:00	\N
260	23	13	attended	2026-12-09 19:30:00	\N
261	23	17	no_show	2026-12-13 19:30:00	\N
262	23	33	attended	2026-11-30 07:30:00	\N
263	23	37	no_show	2026-12-04 07:30:00	\N
264	23	41	attended	2026-12-08 07:30:00	\N
265	23	45	attended	2026-12-12 07:30:00	\N
266	23	49	attended	2026-12-16 07:30:00	\N
267	26	2	attended	2026-12-15 09:00:00	\N
268	26	18	attended	2026-12-14 19:30:00	\N
269	26	46	attended	2026-12-13 07:30:00	\N
270	26	50	attended	2026-12-17 07:30:00	\N
271	4	8	attended	2026-12-04 19:30:00	\N
272	4	12	attended	2026-12-08 19:30:00	\N
273	4	16	no_show	2026-12-12 19:30:00	\N
274	4	20	attended	2026-12-16 19:30:00	\N
275	4	36	no_show	2026-12-03 07:30:00	\N
276	4	40	attended	2026-12-07 07:30:00	\N
277	4	44	attended	2026-12-11 07:30:00	\N
278	4	48	attended	2026-12-15 07:30:00	\N
279	5	3	attended	2026-11-29 19:30:00	\N
280	5	7	attended	2026-12-03 19:30:00	\N
281	5	35	no_show	2026-12-02 07:30:00	\N
282	11	21	booked	2026-12-18 18:09:17.440272	\N
284	23	21	booked	2026-12-18 18:09:17.440272	\N
286	15	21	booked	2026-12-18 18:09:17.440272	\N
288	13	51	booked	2026-12-18 18:09:17.440272	\N
290	17	51	booked	2026-12-18 18:09:17.440272	\N
293	6	22	booked	2026-12-18 18:09:17.440272	\N
295	26	22	booked	2026-12-18 18:09:17.440272	\N
297	14	22	booked	2026-12-18 18:09:17.440272	\N
299	20	52	booked	2026-12-18 18:09:17.440272	\N
300	8	52	booked	2026-12-18 18:09:17.440272	\N
301	4	52	booked	2026-12-18 18:09:17.440272	\N
302	16	52	booked	2026-12-18 18:09:17.440272	\N
306	13	23	booked	2026-12-18 18:09:17.440272	\N
307	17	23	booked	2026-12-18 18:09:17.440272	\N
312	23	53	booked	2026-12-18 18:09:17.440272	\N
314	11	53	booked	2026-12-18 18:09:17.440272	\N
315	15	53	booked	2026-12-18 18:09:17.440272	\N
325	6	54	booked	2026-12-18 18:09:17.440272	\N
326	14	54	booked	2026-12-18 18:09:17.440272	\N
330	11	25	booked	2026-12-18 18:09:17.440272	\N
331	15	25	booked	2026-12-18 18:09:17.440272	\N
332	23	25	booked	2026-12-18 18:09:17.440272	\N
334	17	55	booked	2026-12-18 18:09:17.440272	\N
335	13	55	booked	2026-12-18 18:09:17.440272	\N
341	14	26	booked	2026-12-18 18:09:17.440272	\N
342	6	26	booked	2026-12-18 18:09:17.440272	\N
344	26	26	booked	2026-12-18 18:09:17.440272	\N
345	4	56	booked	2026-12-18 18:09:17.440272	\N
346	8	56	booked	2026-12-18 18:09:17.440272	\N
350	20	56	booked	2026-12-18 18:09:17.440272	\N
353	17	27	booked	2026-12-18 18:09:17.440272	\N
356	13	27	booked	2026-12-18 18:09:17.440272	\N
358	11	57	booked	2026-12-18 18:09:17.440272	\N
360	15	57	booked	2026-12-18 18:09:17.440272	\N
361	23	57	booked	2026-12-18 18:09:17.440272	\N
364	8	28	booked	2026-12-18 18:09:17.440272	\N
365	20	28	booked	2026-12-18 18:09:17.440272	\N
367	4	28	booked	2026-12-18 18:09:17.440272	\N
368	26	58	booked	2026-12-18 18:09:17.440272	\N
369	6	58	booked	2026-12-18 18:09:17.440272	\N
372	14	58	booked	2026-12-18 18:09:17.440272	\N
377	23	29	booked	2026-12-18 18:09:17.440272	\N
378	11	29	booked	2026-12-18 18:09:17.440272	\N
379	13	59	booked	2026-12-18 18:09:17.440272	\N
382	17	59	booked	2026-12-18 18:09:17.440272	\N
387	26	30	booked	2026-12-18 18:09:17.440272	\N
389	6	30	booked	2026-12-18 18:09:17.440272	\N
390	14	30	booked	2026-12-18 18:09:17.440272	\N
391	20	60	booked	2026-12-18 18:09:17.440272	\N
394	8	60	booked	2026-12-18 18:09:17.440272	\N
395	4	60	booked	2026-12-18 18:09:17.440272	\N
397	17	31	booked	2026-12-18 18:09:17.440272	\N
402	13	31	booked	2026-12-18 18:09:17.440272	\N
316	4	24	cancelled	2026-12-18 18:09:17.440272	2026-12-18 18:09:17.440272
317	8	24	cancelled	2026-12-18 18:09:17.440272	2026-12-18 18:09:17.440272
319	16	24	cancelled	2026-12-18 18:09:17.440272	2026-12-18 18:09:17.440272
321	20	24	cancelled	2026-12-18 18:09:17.440272	2026-12-18 18:09:17.440272
324	26	54	cancelled	2026-12-18 18:09:17.440272	2026-12-18 18:09:17.440272
\.


--
-- Data for Name: class_types; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.class_types (class_type_id, name, description) FROM stdin;
1	CrossFit	High-intensity workout
2	Yoga	Flexibility and breathing
\.


--
-- Data for Name: classes; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.classes (class_id, class_type_id, trainer_id, room_id, starts_at, ends_at, max_participants, booked_count) FROM stdin;
21	1	1	1	2026-12-18 19:30:00	2026-12-18 20:30:00	15	3
51	2	2	2	2026-12-19 07:30:00	2026-12-19 08:30:00	10	2
2	2	2	2	2026-12-16 09:00:00	2026-12-16 10:00:00	10	3
3	1	1	1	2026-11-30 19:30:00	2026-11-30 20:30:00	15	8
4	1	1	1	2026-12-01 19:30:00	2026-12-01 20:30:00	15	9
5	1	1	1	2026-12-02 19:30:00	2026-12-02 20:30:00	15	8
6	1	1	1	2026-12-03 19:30:00	2026-12-03 20:30:00	15	7
7	1	1	1	2026-12-04 19:30:00	2026-12-04 20:30:00	15	8
8	1	1	1	2026-12-05 19:30:00	2026-12-05 20:30:00	15	10
9	1	1	1	2026-12-06 19:30:00	2026-12-06 20:30:00	15	8
10	1	1	1	2026-12-07 19:30:00	2026-12-07 20:30:00	15	8
11	1	1	1	2026-12-08 19:30:00	2026-12-08 20:30:00	15	7
12	1	1	1	2026-12-09 19:30:00	2026-12-09 20:30:00	15	10
13	1	1	1	2026-12-10 19:30:00	2026-12-10 20:30:00	15	8
14	1	1	1	2026-12-11 19:30:00	2026-12-11 20:30:00	15	7
15	1	1	1	2026-12-12 19:30:00	2026-12-12 20:30:00	15	7
16	1	1	1	2026-12-13 19:30:00	2026-12-13 20:30:00	15	10
17	1	1	1	2026-12-14 19:30:00	2026-12-14 20:30:00	15	3
18	1	1	1	2026-12-15 19:30:00	2026-12-15 20:30:00	15	3
19	1	1	1	2026-12-16 19:30:00	2026-12-16 20:30:00	15	2
20	1	1	1	2026-12-17 19:30:00	2026-12-17 20:30:00	15	4
32	2	2	2	2026-11-30 07:30:00	2026-11-30 08:30:00	10	9
33	2	2	2	2026-12-01 07:30:00	2026-12-01 08:30:00	10	9
34	2	2	2	2026-12-02 07:30:00	2026-12-02 08:30:00	10	7
35	2	2	2	2026-12-03 07:30:00	2026-12-03 08:30:00	10	8
36	2	2	2	2026-12-04 07:30:00	2026-12-04 08:30:00	10	10
37	2	2	2	2026-12-05 07:30:00	2026-12-05 08:30:00	10	8
38	2	2	2	2026-12-06 07:30:00	2026-12-06 08:30:00	10	8
39	2	2	2	2026-12-07 07:30:00	2026-12-07 08:30:00	10	7
40	2	2	2	2026-12-08 07:30:00	2026-12-08 08:30:00	10	10
41	2	2	2	2026-12-09 07:30:00	2026-12-09 08:30:00	10	8
42	2	2	2	2026-12-10 07:30:00	2026-12-10 08:30:00	10	7
43	2	2	2	2026-12-11 07:30:00	2026-12-11 08:30:00	10	7
44	2	2	2	2026-12-12 07:30:00	2026-12-12 08:30:00	10	10
45	2	2	2	2026-12-13 07:30:00	2026-12-13 08:30:00	10	8
46	2	2	2	2026-12-14 07:30:00	2026-12-14 08:30:00	10	9
47	2	2	2	2026-12-15 07:30:00	2026-12-15 08:30:00	10	2
48	2	2	2	2026-12-16 07:30:00	2026-12-16 08:30:00	10	4
49	2	2	2	2026-12-17 07:30:00	2026-12-17 08:30:00	10	3
50	2	2	2	2026-12-18 07:30:00	2026-12-18 08:30:00	10	3
1	1	1	1	2026-12-15 18:00:00	2026-12-15 19:00:00	2	2
22	1	1	1	2026-12-19 19:30:00	2026-12-19 20:30:00	15	3
52	2	2	2	2026-12-20 07:30:00	2026-12-20 08:30:00	10	4
23	1	1	1	2026-12-20 19:30:00	2026-12-20 20:30:00	15	2
53	2	2	2	2026-12-21 07:30:00	2026-12-21 08:30:00	10	3
25	1	1	1	2026-12-22 19:30:00	2026-12-22 20:30:00	15	3
55	2	2	2	2026-12-23 07:30:00	2026-12-23 08:30:00	10	2
26	1	1	1	2026-12-23 19:30:00	2026-12-23 20:30:00	15	3
56	2	2	2	2026-12-24 07:30:00	2026-12-24 08:30:00	10	3
27	1	1	1	2026-12-24 19:30:00	2026-12-24 20:30:00	15	2
57	2	2	2	2026-12-25 07:30:00	2026-12-25 08:30:00	10	3
28	1	1	1	2026-12-25 19:30:00	2026-12-25 20:30:00	15	3
58	2	2	2	2026-12-26 07:30:00	2026-12-26 08:30:00	10	3
29	1	1	1	2026-12-26 19:30:00	2026-12-26 20:30:00	15	2
59	2	2	2	2026-12-27 07:30:00	2026-12-27 08:30:00	10	2
30	1	1	1	2026-12-27 19:30:00	2026-12-27 20:30:00	15	3
60	2	2	2	2026-12-28 07:30:00	2026-12-28 08:30:00	10	3
31	1	1	1	2026-12-28 19:30:00	2026-12-28 20:30:00	15	2
24	1	1	1	2026-12-21 19:30:00	2026-12-21 20:30:00	15	0
54	2	2	2	2026-12-22 07:30:00	2026-12-22 08:30:00	10	2
\.


--
-- Data for Name: membership_plans; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.membership_plans (plan_id, name, price, duration_days, max_classes_per_week) FROM stdin;
1	Monthly Basic	2500.00	30	3
2	Monthly Unlimited	4000.00	30	\N
3	Yearly Unlimited	36000.00	365	\N
\.


--
-- Data for Name: memberships; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.memberships (membership_id, user_id, plan_id, start_date, end_date, status) FROM stdin;
1	4	1	2026-12-04	2027-01-03	active
2	5	2	2026-11-04	2026-12-04	expired
4	7	2	2026-10-26	2026-11-25	expired
5	8	3	2026-10-19	2027-10-19	active
6	9	1	2026-10-12	2026-11-11	expired
7	10	2	2026-10-05	2026-11-04	expired
8	11	3	2026-09-28	2027-09-28	active
9	12	1	2026-09-21	2026-10-21	expired
10	13	2	2026-12-13	2027-01-12	active
11	14	3	2026-12-06	2027-12-06	active
12	15	1	2026-11-29	2026-12-29	active
13	16	2	2026-11-22	2026-12-22	active
14	17	3	2026-11-15	2027-11-15	active
15	18	1	2026-11-08	2026-12-08	expired
16	19	2	2026-11-01	2026-12-01	expired
17	20	3	2026-10-25	2027-10-25	active
18	21	1	2026-10-18	2026-11-17	expired
19	22	2	2026-10-11	2026-11-10	expired
20	23	3	2026-10-04	2027-10-04	active
21	24	1	2026-09-27	2026-10-27	expired
22	25	2	2026-09-20	2026-10-20	expired
23	26	3	2026-12-12	2027-12-12	active
3	6	3	2026-12-14	2027-12-14	active
\.


--
-- Data for Name: payments; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.payments (payment_id, membership_id, amount, paid_at, method) FROM stdin;
1	1	2500.00	2026-12-14 18:33:24.015622	card
2	2	4000.00	2026-12-14 18:33:24.015622	cash
3	3	10000.00	2026-12-14 18:33:24.015622	transfer
4	4	4000.00	2026-10-26 00:00:00	card
5	5	36000.00	2026-10-19 00:00:00	transfer
6	6	2500.00	2026-10-12 00:00:00	cash
7	7	4000.00	2026-10-05 00:00:00	card
8	8	36000.00	2026-09-28 00:00:00	transfer
9	9	2500.00	2026-09-21 00:00:00	cash
10	10	4000.00	2026-12-13 00:00:00	card
11	11	36000.00	2026-12-06 00:00:00	transfer
12	12	2500.00	2026-11-29 00:00:00	cash
13	13	4000.00	2026-11-22 00:00:00	card
14	14	36000.00	2026-11-15 00:00:00	transfer
15	15	2500.00	2026-11-08 00:00:00	cash
16	16	4000.00	2026-11-01 00:00:00	card
17	17	36000.00	2026-10-25 00:00:00	transfer
18	18	2500.00	2026-10-18 00:00:00	cash
19	19	4000.00	2026-10-11 00:00:00	card
20	20	36000.00	2026-10-04 00:00:00	transfer
21	21	2500.00	2026-09-27 00:00:00	cash
22	22	4000.00	2026-09-20 00:00:00	card
23	23	36000.00	2026-12-12 00:00:00	transfer
25	3	26000.00	2026-12-18 17:53:25.306241	card
\.


--
-- Data for Name: rooms; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.rooms (room_id, name, capacity) FROM stdin;
1	Main Hall	20
2	Yoga Studio	10
\.


--
-- Data for Name: trainers; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.trainers (trainer_id, user_id, specialization) FROM stdin;
1	2	Strength
2	3	Yoga
\.


--
-- Data for Name: users; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.users (user_id, full_name, email, phone, role, created_at, db_username) FROM stdin;
3	Aida Trainer	aida@fittrack.kg	+996700000003	trainer	2026-12-14 18:33:24.015622	\N
6	Timur Member	timur@mail.kg	+996700000006	member	2026-12-14 18:33:24.015622	\N
7	Member 1	member1@mail.kg	+996700100001	member	2026-12-14 18:33:24.015622	\N
8	Member 2	member2@mail.kg	+996700100002	member	2026-12-14 18:33:24.015622	\N
9	Member 3	member3@mail.kg	+996700100003	member	2026-12-14 18:33:24.015622	\N
10	Member 4	member4@mail.kg	+996700100004	member	2026-12-14 18:33:24.015622	\N
11	Member 5	member5@mail.kg	+996700100005	member	2026-12-14 18:33:24.015622	\N
12	Member 6	member6@mail.kg	+996700100006	member	2026-12-14 18:33:24.015622	\N
13	Member 7	member7@mail.kg	+996700100007	member	2026-12-14 18:33:24.015622	\N
14	Member 8	member8@mail.kg	+996700100008	member	2026-12-14 18:33:24.015622	\N
15	Member 9	member9@mail.kg	+996700100009	member	2026-12-14 18:33:24.015622	\N
16	Member 10	member10@mail.kg	+996700100010	member	2026-12-14 18:33:24.015622	\N
17	Member 11	member11@mail.kg	+996700100011	member	2026-12-14 18:33:24.015622	\N
18	Member 12	member12@mail.kg	+996700100012	member	2026-12-14 18:33:24.015622	\N
19	Member 13	member13@mail.kg	+996700100013	member	2026-12-14 18:33:24.015622	\N
20	Member 14	member14@mail.kg	+996700100014	member	2026-12-14 18:33:24.015622	\N
21	Member 15	member15@mail.kg	+996700100015	member	2026-12-14 18:33:24.015622	\N
22	Member 16	member16@mail.kg	+996700100016	member	2026-12-14 18:33:24.015622	\N
23	Member 17	member17@mail.kg	+996700100017	member	2026-12-14 18:33:24.015622	\N
24	Member 18	member18@mail.kg	+996700100018	member	2026-12-14 18:33:24.015622	\N
25	Member 19	member19@mail.kg	+996700100019	member	2026-12-14 18:33:24.015622	\N
26	Member 20	member20@mail.kg	+996700100020	member	2026-12-14 18:33:24.015622	\N
1	Aibek Admin	admin@fittrack.kg	+996700000001	admin	2026-12-14 18:33:24.015622	admin_aibek
2	Nurlan Trainer	nurlan@fittrack.kg	+996700000002	trainer	2026-12-14 18:33:24.015622	trainer_nurlan
4	Bakyt Member	bakyt@mail.kg	+996700000004	member	2026-12-14 18:33:24.015622	member_bakyt
5	Elina Member	elina@mail.kg	+996700000005	member	2026-12-14 18:33:24.015622	member_elina
\.


--
-- Name: bookings_booking_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.bookings_booking_id_seq', 402, true);


--
-- Name: class_types_class_type_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.class_types_class_type_id_seq', 2, true);


--
-- Name: classes_class_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.classes_class_id_seq', 60, true);


--
-- Name: membership_plans_plan_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.membership_plans_plan_id_seq', 3, true);


--
-- Name: memberships_membership_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.memberships_membership_id_seq', 29, true);


--
-- Name: payments_payment_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.payments_payment_id_seq', 29, true);


--
-- Name: rooms_room_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.rooms_room_id_seq', 2, true);


--
-- Name: trainers_trainer_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.trainers_trainer_id_seq', 2, true);


--
-- Name: users_user_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.users_user_id_seq', 30, true);


--
-- Name: bookings bookings_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bookings
    ADD CONSTRAINT bookings_pkey PRIMARY KEY (booking_id);


--
-- Name: class_types class_types_name_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.class_types
    ADD CONSTRAINT class_types_name_key UNIQUE (name);


--
-- Name: class_types class_types_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.class_types
    ADD CONSTRAINT class_types_pkey PRIMARY KEY (class_type_id);


--
-- Name: classes classes_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.classes
    ADD CONSTRAINT classes_pkey PRIMARY KEY (class_id);


--
-- Name: membership_plans membership_plans_name_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.membership_plans
    ADD CONSTRAINT membership_plans_name_key UNIQUE (name);


--
-- Name: membership_plans membership_plans_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.membership_plans
    ADD CONSTRAINT membership_plans_pkey PRIMARY KEY (plan_id);


--
-- Name: memberships memberships_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.memberships
    ADD CONSTRAINT memberships_pkey PRIMARY KEY (membership_id);


--
-- Name: payments payments_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_pkey PRIMARY KEY (payment_id);


--
-- Name: rooms rooms_name_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.rooms
    ADD CONSTRAINT rooms_name_key UNIQUE (name);


--
-- Name: rooms rooms_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.rooms
    ADD CONSTRAINT rooms_pkey PRIMARY KEY (room_id);


--
-- Name: trainers trainers_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.trainers
    ADD CONSTRAINT trainers_pkey PRIMARY KEY (trainer_id);


--
-- Name: trainers trainers_user_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.trainers
    ADD CONSTRAINT trainers_user_id_key UNIQUE (user_id);


--
-- Name: users users_db_username_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_db_username_key UNIQUE (db_username);


--
-- Name: users users_email_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_email_key UNIQUE (email);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (user_id);


--
-- Name: idx_bookings_class; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_bookings_class ON public.bookings USING btree (class_id);


--
-- Name: idx_bookings_user; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_bookings_user ON public.bookings USING btree (user_id);


--
-- Name: idx_classes_starts; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_classes_starts ON public.classes USING btree (starts_at);


--
-- Name: idx_memberships_user; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_memberships_user ON public.memberships USING btree (user_id, status);


--
-- Name: idx_payments_membership; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_payments_membership ON public.payments USING btree (membership_id);


--
-- Name: one_active_booking; Type: INDEX; Schema: public; Owner: postgres
--

CREATE UNIQUE INDEX one_active_booking ON public.bookings USING btree (user_id, class_id) WHERE ((status)::text = 'booked'::text);


--
-- Name: memberships trg_check_activation; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_check_activation BEFORE UPDATE OF status ON public.memberships FOR EACH ROW EXECUTE FUNCTION public.check_activation();


--
-- Name: bookings trg_check_booking; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_check_booking BEFORE INSERT ON public.bookings FOR EACH ROW EXECUTE FUNCTION public.check_booking();


--
-- Name: payments trg_process_payment; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_process_payment AFTER INSERT ON public.payments FOR EACH ROW EXECUTE FUNCTION public.process_payment();


--
-- Name: bookings trg_update_seats; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_update_seats AFTER INSERT OR UPDATE OF status ON public.bookings FOR EACH ROW EXECUTE FUNCTION public.update_seats();


--
-- Name: bookings bookings_class_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bookings
    ADD CONSTRAINT bookings_class_id_fkey FOREIGN KEY (class_id) REFERENCES public.classes(class_id);


--
-- Name: bookings bookings_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bookings
    ADD CONSTRAINT bookings_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- Name: classes classes_class_type_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.classes
    ADD CONSTRAINT classes_class_type_id_fkey FOREIGN KEY (class_type_id) REFERENCES public.class_types(class_type_id);


--
-- Name: classes classes_room_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.classes
    ADD CONSTRAINT classes_room_id_fkey FOREIGN KEY (room_id) REFERENCES public.rooms(room_id);


--
-- Name: classes classes_trainer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.classes
    ADD CONSTRAINT classes_trainer_id_fkey FOREIGN KEY (trainer_id) REFERENCES public.trainers(trainer_id);


--
-- Name: memberships memberships_plan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.memberships
    ADD CONSTRAINT memberships_plan_id_fkey FOREIGN KEY (plan_id) REFERENCES public.membership_plans(plan_id);


--
-- Name: memberships memberships_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.memberships
    ADD CONSTRAINT memberships_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- Name: payments payments_membership_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_membership_id_fkey FOREIGN KEY (membership_id) REFERENCES public.memberships(membership_id);


--
-- Name: trainers trainers_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.trainers
    ADD CONSTRAINT trainers_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- Name: bookings admin_all; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY admin_all ON public.bookings TO fittrack_admin USING (true) WITH CHECK (true);


--
-- Name: memberships admin_all; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY admin_all ON public.memberships TO fittrack_admin USING (true) WITH CHECK (true);


--
-- Name: payments admin_all; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY admin_all ON public.payments TO fittrack_admin USING (true) WITH CHECK (true);


--
-- Name: users admin_all; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY admin_all ON public.users TO fittrack_admin USING (true) WITH CHECK (true);


--
-- Name: bookings; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.bookings ENABLE ROW LEVEL SECURITY;

--
-- Name: bookings member_book; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY member_book ON public.bookings FOR INSERT TO fittrack_member WITH CHECK ((user_id = ( SELECT users.user_id
   FROM public.users
  WHERE ((users.db_username)::text = CURRENT_USER))));


--
-- Name: bookings member_cancel; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY member_cancel ON public.bookings FOR UPDATE TO fittrack_member USING ((user_id = ( SELECT users.user_id
   FROM public.users
  WHERE ((users.db_username)::text = CURRENT_USER)))) WITH CHECK (((status)::text = 'cancelled'::text));


--
-- Name: bookings member_read; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY member_read ON public.bookings FOR SELECT TO fittrack_member USING ((user_id = ( SELECT users.user_id
   FROM public.users
  WHERE ((users.db_username)::text = CURRENT_USER))));


--
-- Name: memberships member_read; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY member_read ON public.memberships FOR SELECT TO fittrack_member USING ((user_id = ( SELECT users.user_id
   FROM public.users
  WHERE ((users.db_username)::text = CURRENT_USER))));


--
-- Name: payments member_read; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY member_read ON public.payments FOR SELECT TO fittrack_member USING ((membership_id IN ( SELECT m.membership_id
   FROM (public.memberships m
     JOIN public.users u ON ((u.user_id = m.user_id)))
  WHERE ((u.db_username)::text = CURRENT_USER))));


--
-- Name: users member_read; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY member_read ON public.users FOR SELECT TO fittrack_member USING (((db_username)::text = CURRENT_USER));


--
-- Name: memberships; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.memberships ENABLE ROW LEVEL SECURITY;

--
-- Name: payments; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;

--
-- Name: bookings trainer_mark; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY trainer_mark ON public.bookings FOR UPDATE TO fittrack_trainer USING ((class_id IN ( SELECT c.class_id
   FROM ((public.classes c
     JOIN public.trainers t ON ((t.trainer_id = c.trainer_id)))
     JOIN public.users u ON ((u.user_id = t.user_id)))
  WHERE ((u.db_username)::text = CURRENT_USER)))) WITH CHECK (((status)::text = ANY ((ARRAY['attended'::character varying, 'no_show'::character varying])::text[])));


--
-- Name: bookings trainer_read; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY trainer_read ON public.bookings FOR SELECT TO fittrack_trainer USING ((class_id IN ( SELECT c.class_id
   FROM ((public.classes c
     JOIN public.trainers t ON ((t.trainer_id = c.trainer_id)))
     JOIN public.users u ON ((u.user_id = t.user_id)))
  WHERE ((u.db_username)::text = CURRENT_USER))));


--
-- Name: users trainer_read; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY trainer_read ON public.users FOR SELECT TO fittrack_trainer USING ((((db_username)::text = CURRENT_USER) OR ((role)::text = 'member'::text)));


--
-- Name: users; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;

--
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: pg_database_owner
--

GRANT USAGE ON SCHEMA public TO fittrack_admin;
GRANT USAGE ON SCHEMA public TO fittrack_trainer;
GRANT USAGE ON SCHEMA public TO fittrack_member;


--
-- Name: FUNCTION expire_memberships(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.expire_memberships() FROM PUBLIC;
GRANT ALL ON FUNCTION public.expire_memberships() TO fittrack_admin;


--
-- Name: TABLE users; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.users TO fittrack_admin;
GRANT SELECT ON TABLE public.users TO fittrack_trainer;
GRANT SELECT ON TABLE public.users TO fittrack_member;


--
-- Name: TABLE bookings; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.bookings TO fittrack_admin;
GRANT SELECT ON TABLE public.bookings TO fittrack_trainer;
GRANT SELECT ON TABLE public.bookings TO fittrack_member;


--
-- Name: COLUMN bookings.user_id; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(user_id) ON TABLE public.bookings TO fittrack_member;


--
-- Name: COLUMN bookings.class_id; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(class_id) ON TABLE public.bookings TO fittrack_member;


--
-- Name: COLUMN bookings.status; Type: ACL; Schema: public; Owner: postgres
--

GRANT UPDATE(status) ON TABLE public.bookings TO fittrack_trainer;
GRANT UPDATE(status) ON TABLE public.bookings TO fittrack_member;


--
-- Name: COLUMN bookings.cancelled_at; Type: ACL; Schema: public; Owner: postgres
--

GRANT UPDATE(cancelled_at) ON TABLE public.bookings TO fittrack_member;


--
-- Name: SEQUENCE bookings_booking_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.bookings_booking_id_seq TO fittrack_admin;
GRANT USAGE ON SEQUENCE public.bookings_booking_id_seq TO fittrack_member;


--
-- Name: TABLE class_types; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.class_types TO fittrack_admin;
GRANT SELECT ON TABLE public.class_types TO fittrack_trainer;
GRANT SELECT ON TABLE public.class_types TO fittrack_member;


--
-- Name: SEQUENCE class_types_class_type_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.class_types_class_type_id_seq TO fittrack_admin;


--
-- Name: TABLE classes; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.classes TO fittrack_admin;
GRANT SELECT ON TABLE public.classes TO fittrack_trainer;
GRANT SELECT ON TABLE public.classes TO fittrack_member;


--
-- Name: SEQUENCE classes_class_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.classes_class_id_seq TO fittrack_admin;


--
-- Name: TABLE membership_plans; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.membership_plans TO fittrack_admin;
GRANT SELECT ON TABLE public.membership_plans TO fittrack_member;


--
-- Name: SEQUENCE membership_plans_plan_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.membership_plans_plan_id_seq TO fittrack_admin;


--
-- Name: TABLE memberships; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.memberships TO fittrack_admin;
GRANT SELECT ON TABLE public.memberships TO fittrack_member;


--
-- Name: TABLE payments; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.payments TO fittrack_admin;
GRANT SELECT ON TABLE public.payments TO fittrack_member;


--
-- Name: TABLE membership_status; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT ON TABLE public.membership_status TO fittrack_admin;
GRANT SELECT ON TABLE public.membership_status TO fittrack_member;


--
-- Name: SEQUENCE memberships_membership_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.memberships_membership_id_seq TO fittrack_admin;


--
-- Name: SEQUENCE payments_payment_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.payments_payment_id_seq TO fittrack_admin;


--
-- Name: TABLE rooms; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.rooms TO fittrack_admin;
GRANT SELECT ON TABLE public.rooms TO fittrack_trainer;
GRANT SELECT ON TABLE public.rooms TO fittrack_member;


--
-- Name: SEQUENCE rooms_room_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.rooms_room_id_seq TO fittrack_admin;


--
-- Name: TABLE trainers; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.trainers TO fittrack_admin;
GRANT SELECT ON TABLE public.trainers TO fittrack_trainer;
GRANT SELECT ON TABLE public.trainers TO fittrack_member;


--
-- Name: SEQUENCE trainers_trainer_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.trainers_trainer_id_seq TO fittrack_admin;


--
-- Name: SEQUENCE users_user_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.users_user_id_seq TO fittrack_admin;


--
-- PostgreSQL database dump complete
--

\unrestrict 0UEGVTMGnZI7xIAVN9HZM5pG7qKX72WU3cDPbGoNhEfsDZjUsyY3vHEY8TmVUi6

