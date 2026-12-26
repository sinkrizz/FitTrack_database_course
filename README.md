# FitTrack: Gym Membership Management and Class Booking

**Final Database Project**

## 1. Project Description

FitTrack is a relational database with a website for running a gym. The front desk registers people, sells memberships, takes payments and plans classes. Trainers see who is coming to their classes and mark attendance. Members book and cancel classes.

The business rules, such as seat limits and paid memberships, are kept inside PostgreSQL. They apply in the same way on the website and in pgAdmin.

## 2. Main Features

- Login with three roles: Admin, Trainer and Member
- Membership plans, sales and renewals
- Payments, with automatic activation once a membership is fully paid
- Class booking with a seat limit and a weekly limit for each plan
- Cancellations that free the seat automatically
- Class schedule with no room or trainer clashes
- Attendance marking by trainers
- Membership expiry
- Reports on revenue, attendance and trainer workload
- Row Level Security
- Transactions, indexing and SQL injection demos
- Backup and restore

## 3. Technologies

- PostgreSQL 18 and pgAdmin 4
- SQL and PL/pgSQL
- Python 3.11, Flask and psycopg 3
- HTML and CSS
- Visual Studio Code, Git Bash and GitHub
- Windows

## 4. Database Design

The database has nine tables: `users`, `membership_plans`, `memberships`, `payments`, `trainers`, `rooms`, `class_types`, `classes` and `bookings`.

<img width="2312" height="1943" alt="er_diagram" src="https://github.com/user-attachments/assets/8f8bae9f-bd7c-4c53-8745-ec1ea39b7d7a" />

- **One-to-one:** a trainer is linked to one user account
- **One-to-many:** a member has many memberships, and a membership has many payments
- **Many-to-many:** members and classes, connected through `bookings`

The design follows Third Normal Form (3NF), with one deliberate exception. `classes.booked_count` could be counted from `bookings`, but it is stored so that the seat limit can be checked quickly. A trigger keeps it correct.

## 5. Project Structure

| File | Description |
|---|---|
| `users.sql`, `membership_plans.sql`, `memberships.sql`, `payments.sql`, `trainers.sql`, `rooms.sql`, `class_types.sql`, `classes.sql`, `bookings.sql` | One file for each table, with its constraints |
| `sample_data.sql`, `sample_bookings.sql` | Sample data |
| `booking_rules.sql` | Booking rules, seat counting and cancellation |
| `payment_status.sql` | Payment status, activation and expiry |
| `roles_access.sql` | Roles, permissions and Row Level Security |
| `reports.sql` | Reports with joins, subqueries, CTEs and window functions |
| `transactions.sql` | Transactions and ACID |
| `indexing.sql` | Indexing and performance |
| `sql_injection.sql` | SQL injection attack and defense |
| `booking_tests.sql`, `payment_tests.sql`, `access_tests.sql` | Tests of the rules and permissions |
| `backup/`, `backup_demo.sql` | Backup and restore |
| `website.sql` | Extra rules and functions used by the website |
| `website/` | The Flask website |
| `setup.sql`, `setup.bat` | Build the whole database |

## 6. Installation and Setup

Install PostgreSQL 18 and Python 3.11, then open Git Bash in the FitTrack_Project folder.

**Create the database.** This is for a computer that does not have `fit_track` yet:

```
export PATH="$PATH:/c/Program Files/PostgreSQL/18/bin"
createdb -U postgres -h localhost fit_track
psql -U postgres -h localhost -d fit_track -f setup.sql
```

**Start the website:**

```
cd website
py -m venv venv
source venv/Scripts/activate
python -m pip install -r requirements.txt
python app.py
```

Then open http://127.0.0.1:5000

`setup.bat` builds a separate copy called `fit_track_fresh`, to check that the setup works from zero. The website uses `fit_track`.

## 7. User Authentication

Each person logs in with their own PostgreSQL role, and PostgreSQL checks the password. The website has no password table.

These demo accounts use sample data, and their password is `fittrack123`:

| Username | Role |
|---|---|
| `admin_aibek` | Admin |
| `trainer_nurlan` | Trainer |
| `member_bakyt` | Member with an active membership |
| `member_elina` | Member with an expired membership |

## 8. Memberships and Payments

A new membership starts as `pending`. A member can pay in parts, and the membership becomes `active` when the full price is paid. Overpayment is refused.

The `membership_status` view shows what was paid, what is left and how many days remain:

```sql
SELECT * FROM membership_status;
```

An admin marks finished memberships as expired with one function:

```sql
SELECT expire_memberships();
```

## 9. Class Booking Rules

A booking is refused when:

- the class is full or has already started
- the member has no active, paid membership on the class date
- the member already has a class at that time
- the plan's weekly limit is reached

When a booking is cancelled, the free seat appears again automatically.

## 10. Reports

`reports.sql` includes:

- Revenue for each plan and for each month
- Unpaid balances and memberships that expire soon
- Upcoming classes with taken and free seats
- Attendance for each class type
- Most active members
- Trainer workload

The admin also has a Reports page on the website.

## 11. Data Security

- `GRANT` controls what each role can do.
- Row Level Security controls which rows each role can see.
- Members see only their own bookings, memberships and payments.
- Trainers see bookings only for their own classes, and they cannot see payments.
- The website sends values to SQL as parameters, which protects it from SQL injection.

`access_tests.sql` checks these permissions, and `sql_injection.sql` shows an attack and how to stop it.

## 12. Transaction Management

`transactions.sql` shows `BEGIN`, `COMMIT`, `ROLLBACK`, `SAVEPOINT` and isolation levels. One example has two people trying to book the last seat at the same moment. Only one of them gets it.

## 13. Database Performance

`indexing.sql` creates a test table with 300,000 rows and compares the same query before and after adding an index:

```sql
EXPLAIN ANALYZE SELECT * FROM booking_log_test WHERE user_id = 42;
```

The project also has indexes on the columns used most often to find bookings, classes, memberships and payments.

## 14. Backup and Restore

- `backup/backup.bat` saves the database with `pg_dump`.
- `backup/restore.bat` loads a backup into a new database, `fit_track_restored`, with `pg_restore`.
- `backup_demo.sql` compares the row counts of both databases.

PostgreSQL roles are not part of the backup, so they must already exist on the server.

## 15. Final Defense Scenarios

1. Log in as an admin, a trainer and a member.
2. Register a member, sell a membership and take the payment.
3. Book a class and see the free seats go down.
4. Try to book a full class, or book with an expired membership.
5. Show the class schedule and the trainers.
6. Check payment status and membership expiry.
7. Cancel a booking and see the seat become free.
8. Open the reports.
9. Show that each role sees only what it should.

## 16. Limitations and Future Improvements

- The website runs only on a local computer.
- Payments are recorded by the admin, with no online payment.
- Memberships expire when an admin runs the expiry check, not on a timer.
- Possible additions are a waiting list for full classes and email reminders.

## 17. Conclusion

FitTrack shows how a relational database can run the daily work of a gym. The tables hold the data, triggers protect the rules, and PostgreSQL roles decide who can see and change what.
