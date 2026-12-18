-- S1. UNSAFE search: glues user input straight into the SQL text
CREATE OR REPLACE FUNCTION find_member_unsafe(p_email TEXT) RETURNS SETOF users AS $$
BEGIN
    RETURN QUERY EXECUTE
        'SELECT * FROM users WHERE email = ''' || p_email || '''';
END;
$$ LANGUAGE plpgsql;

-- S2. Normal use: returns only Bakyt
SELECT * FROM find_member_unsafe('bakyt@mail.kg');

-- S3. ATTACK: the "email" typed is   ' OR '1'='1
-- The query becomes:  ... WHERE email = '' OR '1'='1'   -> always true
-- Result: ALL users leak out
SELECT * FROM find_member_unsafe(''' OR ''1''=''1');

-- S4. ATTACK 2: the "email" typed is   x' OR role = 'admin
-- Finds the admin account without knowing its email
SELECT * FROM find_member_unsafe('x'' OR role = ''admin');


-- S5. SAFE version 1: the input is a PARAMETER, never part of the SQL text
CREATE OR REPLACE FUNCTION find_member_safe(p_email TEXT) RETURNS SETOF users AS $$
BEGIN
    RETURN QUERY SELECT * FROM users WHERE email = p_email;
END;
$$ LANGUAGE plpgsql;

-- Same attacks -> 0 rows (it looks for a user whose email literally is ' OR '1'='1)
SELECT * FROM find_member_safe(''' OR ''1''=''1');
SELECT * FROM find_member_safe('x'' OR role = ''admin');
-- Normal use still works
SELECT * FROM find_member_safe('bakyt@mail.kg');


-- S6. SAFE version 2: dynamic SQL done right, with a placeholder $1 and USING
CREATE OR REPLACE FUNCTION find_member_safe2(p_email TEXT) RETURNS SETOF users AS $$
BEGIN
    RETURN QUERY EXECUTE 'SELECT * FROM users WHERE email = $1' USING p_email;
END;
$$ LANGUAGE plpgsql;

SELECT * FROM find_member_safe2(''' OR ''1''=''1');   -- 0 rows


-- S7. SAFE version 3: a PREPARED statement (what websites use under the hood)
PREPARE find_user(TEXT) AS
    SELECT full_name, email, role FROM users WHERE email = $1;
EXECUTE find_user(''' OR ''1''=''1');                  -- 0 rows
EXECUTE find_user('bakyt@mail.kg');                    -- 1 row
DEALLOCATE find_user;


-- S8. SECOND LINE OF DEFENSE: roles + Row Level Security.
-- Even if an attack gets through, a member can only ever see their own row.
GRANT EXECUTE ON FUNCTION find_member_unsafe(TEXT) TO fittrack_member;
SET ROLE member_bakyt;
SELECT * FROM find_member_unsafe(''' OR ''1''=''1');   -- only Bakyt, not everyone
RESET ROLE;


-- S9. Clean up: never leave the unsafe function in a real database
DROP FUNCTION find_member_unsafe(TEXT);