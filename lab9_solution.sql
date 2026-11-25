-- ============================================================
-- Laboratory Work 9: Stored Procedures and User-Defined Functions
-- Solution script (Parts 2-7)
-- Run lab9_setup.sql first (Part 1), then this file, in psql:
--   \i lab9_setup.sql
--   \i lab9_solution.sql
-- Statements marked "EXPECTED ERROR" fail on purpose (4.3, 5.3, 5.4, 6.1, 6.3).
-- ============================================================

-- ------------------------------------------------------------
-- Part 2: Your First Function
-- ------------------------------------------------------------

-- Worked example
CREATE OR REPLACE FUNCTION inc(val INTEGER) RETURNS INTEGER AS $$
DECLARE
    result INTEGER;
BEGIN
    result := val + 1;
    RETURN result;
END; $$
LANGUAGE plpgsql;

SELECT inc(10);                                   -- 11

-- Exercise 2.1: rental_days
CREATE OR REPLACE FUNCTION rental_days(p_rental_id INT) RETURNS INT AS $$
DECLARE
    v_days INT;
BEGIN
    SELECT end_date - start_date INTO v_days
    FROM rentals
    WHERE rental_id = p_rental_id;
    RETURN v_days;
END; $$ LANGUAGE plpgsql;

SELECT rental_days(2);                            -- 5
SELECT rental_days(11);                           -- 8
SELECT rental_days(19);                           -- NULL (end_date is NULL)
SELECT rental_days(999);                          -- NULL (no such row)

-- Exercise 2.2: member_rental_count
CREATE OR REPLACE FUNCTION member_rental_count(p_member_id INT) RETURNS INT AS $$
DECLARE
    v_cnt INT;
BEGIN
    SELECT COUNT(*) INTO v_cnt FROM rentals WHERE member_id = p_member_id;
    RETURN v_cnt;
END; $$ LANGUAGE plpgsql;

SELECT member_rental_count(1);                    -- 5
SELECT member_rental_count(5);                    -- 4
SELECT member_rental_count(6);                    -- 0
SELECT member_rental_count(99);                   -- 0

-- Exercise 2.3: station_city
CREATE OR REPLACE FUNCTION station_city(p_station_id INT) RETURNS VARCHAR AS $$
DECLARE
    v_city VARCHAR;
BEGIN
    SELECT city INTO v_city FROM stations WHERE station_id = p_station_id;
    RETURN v_city;
END; $$ LANGUAGE plpgsql;

SELECT station_city(30);                          -- Astana
SELECT station_city(77);                          -- NULL

-- Exercise 2.4: function inside a query
SELECT rental_id, member_id, rental_days(rental_id) AS duration_days
FROM rentals
WHERE rental_days(rental_id) > 4
ORDER BY duration_days DESC, rental_id;

-- ------------------------------------------------------------
-- Part 3: Parameter Modes
-- ------------------------------------------------------------

-- Exercise 3.1: IN parameters
CREATE OR REPLACE FUNCTION fee_with_discount(p_fee NUMERIC, p_percent NUMERIC)
RETURNS NUMERIC AS $$
BEGIN
    RETURN ROUND(p_fee * (1 - p_percent / 100), 2);
END; $$ LANGUAGE plpgsql;

SELECT fee_with_discount(74.00, 15);              -- 62.90

-- Exercise 3.2: OUT parameters
CREATE OR REPLACE FUNCTION member_stats(
    p_member_id INT,
    OUT rental_cnt INT,
    OUT total_fee NUMERIC,
    OUT last_start DATE)
AS $$
BEGIN
    SELECT COUNT(*), COALESCE(SUM(fee), 0), MAX(start_date)
    INTO rental_cnt, total_fee, last_start
    FROM rentals
    WHERE member_id = p_member_id;
END; $$ LANGUAGE plpgsql;

SELECT member_stats(3);
SELECT * FROM member_stats(3);
SELECT * FROM member_stats(6);

-- Exercise 3.3: INOUT parameters
CREATE OR REPLACE FUNCTION apply_late_fee(INOUT p_fee NUMERIC)
AS $$
BEGIN
    p_fee := p_fee + 5.00;
END; $$ LANGUAGE plpgsql;

SELECT apply_late_fee(fee) FROM rentals WHERE rental_id = 1;   -- 18.50

-- Exercise 3.4: VARIADIC parameters
CREATE OR REPLACE FUNCTION fee_summary(
    VARIADIC p_fees NUMERIC[],
    OUT total NUMERIC,
    OUT average NUMERIC,
    OUT largest NUMERIC)
AS $$
BEGIN
    SELECT SUM(p_fees[i]), ROUND(AVG(p_fees[i]), 2), MAX(p_fees[i])
    INTO total, average, largest
    FROM generate_subscripts(p_fees, 1) g(i);
END; $$ LANGUAGE plpgsql;

SELECT * FROM fee_summary(13.50, 35.00, 18.50, 31.50);
-- EXPECTED ERROR: no arguments at all
SELECT * FROM fee_summary();

-- Exercise 3.5: answers are in the written report (no code).

-- ------------------------------------------------------------
-- Part 4: Default Values and Function Overloading
-- ------------------------------------------------------------

-- Exercise 4.1
CREATE OR REPLACE FUNCTION total_fees(p_member_id INT) RETURNS NUMERIC AS $$
DECLARE
    v_total NUMERIC;
BEGIN
    SELECT COALESCE(SUM(fee), 0) INTO v_total
    FROM rentals
    WHERE member_id = p_member_id;
    RETURN v_total;
END; $$ LANGUAGE plpgsql;

SELECT total_fees(1);                             -- 98.50
SELECT total_fees(6);                             -- 0

-- Exercise 4.2: overloading with a cut-off date
CREATE OR REPLACE FUNCTION total_fees(p_member_id INT, p_from_date DATE)
RETURNS NUMERIC AS $$
DECLARE
    v_total NUMERIC;
BEGIN
    SELECT COALESCE(SUM(fee), 0) INTO v_total
    FROM rentals
    WHERE member_id = p_member_id
      AND start_date >= p_from_date;
    RETURN v_total;
END; $$ LANGUAGE plpgsql;

SELECT total_fees(1, DATE '2024-01-01');          -- 98.50
SELECT total_fees(1, DATE '2025-01-01');          -- 50.00

\df total_fees

-- Exercise 4.3: default value (replaces the 2-parameter version in place)
CREATE OR REPLACE FUNCTION total_fees(p_member_id INT,
                                      p_from_date DATE DEFAULT DATE '2025-01-01')
RETURNS NUMERIC AS $$
DECLARE
    v_total NUMERIC;
BEGIN
    SELECT COALESCE(SUM(fee), 0) INTO v_total
    FROM rentals
    WHERE member_id = p_member_id
      AND start_date >= p_from_date;
    RETURN v_total;
END; $$ LANGUAGE plpgsql;

-- EXPECTED ERROR: function total_fees(integer) is not unique
SELECT total_fees(1);

-- Exercise 4.4: resolve the ambiguity
DROP FUNCTION total_fees(INTEGER);
SELECT total_fees(1);                             -- 50.00

-- Exercise 4.5: overloading on type
CREATE OR REPLACE FUNCTION total_fees(p_member_name VARCHAR) RETURNS NUMERIC AS $$
DECLARE
    v_total NUMERIC;
BEGIN
    SELECT COALESCE(SUM(r.fee), 0) INTO v_total
    FROM rentals r
    JOIN members m ON m.member_id = r.member_id
    WHERE m.full_name = p_member_name;
    RETURN v_total;
END; $$ LANGUAGE plpgsql;

SELECT total_fees('Aisha Nurlanova');             -- 98.50
SELECT total_fees(1);                             -- 50.00

-- ------------------------------------------------------------
-- Part 5: Functions That Return a Table
-- ------------------------------------------------------------

-- Exercise 5.1
CREATE OR REPLACE FUNCTION find_bikes(p_pattern VARCHAR)
RETURNS TABLE (found_id INT, found_model VARCHAR, found_rate NUMERIC) AS $$
BEGIN
    RETURN QUERY
    SELECT b.bike_id, b.model, b.daily_rate
    FROM bikes b
    WHERE b.model ILIKE p_pattern
    ORDER BY b.bike_id;
END; $$ LANGUAGE plpgsql;

SELECT * FROM find_bikes('%road%');
SELECT * FROM find_bikes('%Mini');
SELECT find_bikes('%road%');                      -- one composite column

-- Exercise 5.2
CREATE OR REPLACE FUNCTION member_history(p_member_id INT)
RETURNS TABLE (h_rental_id INT, h_model VARCHAR, h_station VARCHAR,
               h_days INT, h_fee NUMERIC) AS $$
BEGIN
    RETURN QUERY
    SELECT r.rental_id, b.model, s.station_name,
           (r.end_date - r.start_date), r.fee
    FROM rentals r
    JOIN bikes b    ON b.bike_id = r.bike_id
    JOIN stations s ON s.station_id = b.station_id
    WHERE r.member_id = p_member_id
    ORDER BY r.start_date;
END; $$ LANGUAGE plpgsql;

SELECT * FROM member_history(3);

-- Exercise 5.3: name collision
-- EXPECTED ERROR at call time: column reference "bike_id" is ambiguous
CREATE OR REPLACE FUNCTION bike_list(p_station_id INT)
RETURNS TABLE (bike_id INT, model VARCHAR) AS $$
BEGIN
    RETURN QUERY SELECT bike_id, model FROM bikes WHERE station_id = p_station_id;
END; $$ LANGUAGE plpgsql;

SELECT * FROM bike_list(10);

-- Fix 1: rename the output columns (the old function must be dropped first,
-- because CREATE OR REPLACE cannot change the output column names)
DROP FUNCTION bike_list(INT);
CREATE OR REPLACE FUNCTION bike_list(p_station_id INT)
RETURNS TABLE (out_bike_id INT, out_model VARCHAR) AS $$
BEGIN
    RETURN QUERY SELECT bike_id, model FROM bikes WHERE station_id = p_station_id;
END; $$ LANGUAGE plpgsql;

SELECT * FROM bike_list(10);

-- Fix 2: keep the original names, qualify the table columns with an alias
DROP FUNCTION bike_list(INT);
CREATE OR REPLACE FUNCTION bike_list(p_station_id INT)
RETURNS TABLE (bike_id INT, model VARCHAR) AS $$
BEGIN
    RETURN QUERY SELECT b.bike_id, b.model FROM bikes b WHERE b.station_id = p_station_id;
END; $$ LANGUAGE plpgsql;

SELECT * FROM bike_list(10);

-- Exercise 5.4: casting the output
-- First version WITHOUT a cast
-- EXPECTED ERROR at call time: structure of query does not match function result type
CREATE OR REPLACE FUNCTION station_board(p_city VARCHAR)
RETURNS TABLE (s_name VARCHAR, s_bikes INT, s_free INT) AS $$
BEGIN
    RETURN QUERY
    SELECT s.station_name, COUNT(b.bike_id), s.capacity - COUNT(b.bike_id)
    FROM stations s
    LEFT JOIN bikes b ON b.station_id = s.station_id
    WHERE s.city = p_city
    GROUP BY s.station_id, s.station_name, s.capacity
    ORDER BY s.station_id;
END; $$ LANGUAGE plpgsql;

SELECT * FROM station_board('Almaty');

-- Fixed version with explicit casts (same signature, so OR REPLACE works)
CREATE OR REPLACE FUNCTION station_board(p_city VARCHAR)
RETURNS TABLE (s_name VARCHAR, s_bikes INT, s_free INT) AS $$
BEGIN
    RETURN QUERY
    SELECT s.station_name,
           COUNT(b.bike_id)::INT,
           (s.capacity - COUNT(b.bike_id))::INT
    FROM stations s
    LEFT JOIN bikes b ON b.station_id = s.station_id
    WHERE s.city = p_city
    GROUP BY s.station_id, s.station_name, s.capacity
    ORDER BY s.station_id;
END; $$ LANGUAGE plpgsql;

SELECT * FROM station_board('Almaty');
SELECT * FROM station_board('Astana');

-- ------------------------------------------------------------
-- Part 6: Block Structure, DO Blocks and Subblocks
-- ------------------------------------------------------------

-- Exercise 6.1
DO $$
<<rental_report>>
DECLARE
    total_rentals INTEGER := 0;
BEGIN
    SELECT COUNT(*) INTO total_rentals FROM rentals;
    RAISE NOTICE 'The rentals table holds % rows.', total_rentals;
END rental_report; $$;

-- Exercise 6.1 question: mismatching end label
-- EXPECTED ERROR: end label "wrong_label" differs from block's label "rental_report"
DO $$
<<rental_report>>
DECLARE
    total_rentals INTEGER := 0;
BEGIN
    SELECT COUNT(*) INTO total_rentals FROM rentals;
END wrong_label; $$;

-- Exercise 6.2: subblock and a hidden variable
DO $$
<<rental_report>>
DECLARE
    total_rentals INTEGER := 0;
    fee_total     NUMERIC;
BEGIN
    SELECT COUNT(*) INTO total_rentals FROM rentals;
    RAISE NOTICE 'The rentals table holds % rows.', total_rentals;

    SELECT SUM(fee) INTO fee_total FROM rentals;
    RAISE NOTICE '1) outer fee_total before the subblock: %', fee_total;

    DECLARE
        fee_total NUMERIC;                        -- hides the outer variable
    BEGIN
        SELECT SUM(fee) INTO fee_total
        FROM rentals
        WHERE start_date >= DATE '2025-01-01';
        RAISE NOTICE '2) subblock fee_total (since 2025-01-01): %', fee_total;
        RAISE NOTICE '3) outer fee_total via the label: %', rental_report.fee_total;
    END;

    RAISE NOTICE '4) outer fee_total after the subblock: %', fee_total;
END rental_report; $$;

-- Exercise 6.3: declarations are local
-- EXPECTED ERROR: column "inner_val" does not exist
DO $$
<<rental_report>>
BEGIN
    DECLARE
        inner_val NUMERIC;
    BEGIN
        SELECT SUM(fee) INTO inner_val FROM rentals;
        RAISE NOTICE 'first subblock: %', inner_val;
    END;

    DECLARE
        other NUMERIC;
    BEGIN
        RAISE NOTICE 'second subblock: %', inner_val;   -- not visible here
    END;
END rental_report; $$;

-- Fix: declare the variable in the outer block
DO $$
<<rental_report>>
DECLARE
    inner_val NUMERIC;
BEGIN
    DECLARE
        a NUMERIC;
    BEGIN
        SELECT SUM(fee) INTO inner_val FROM rentals;
        RAISE NOTICE 'first subblock: %', inner_val;
    END;

    DECLARE
        b NUMERIC;
    BEGIN
        RAISE NOTICE 'second subblock: %', inner_val;
    END;
END rental_report; $$;

-- Exercise 6.4: from a block to a function
CREATE OR REPLACE FUNCTION fee_split(
    p_from_date DATE,
    OUT before_total NUMERIC,
    OUT after_total NUMERIC)
AS $$
BEGIN
    SELECT COALESCE(SUM(fee) FILTER (WHERE start_date <  p_from_date), 0),
           COALESCE(SUM(fee) FILTER (WHERE start_date >= p_from_date), 0)
    INTO before_total, after_total
    FROM rentals;
END; $$ LANGUAGE plpgsql;

SELECT * FROM fee_split(DATE '2025-01-01');
SELECT f.before_total + f.after_total AS sum_of_parts,
       (SELECT SUM(fee) FROM rentals)  AS table_total
FROM fee_split(DATE '2025-01-01') f;

-- ------------------------------------------------------------
-- Part 7: Practical Scenarios
-- ------------------------------------------------------------

-- Exercise 7.1: station_load
-- Capacity 0 -> the percentage is undefined, so the function returns NULL
-- (NULLIF turns the zero divisor into NULL; 0% would wrongly claim "empty").
CREATE OR REPLACE FUNCTION station_load(
    p_station_id INT,
    OUT bikes_parked INT,
    OUT capacity_pct NUMERIC)
AS $$
BEGIN
    SELECT COUNT(*) INTO bikes_parked
    FROM bikes
    WHERE station_id = p_station_id;

    SELECT ROUND(100.0 * bikes_parked / NULLIF(capacity, 0), 1)
    INTO capacity_pct
    FROM stations
    WHERE station_id = p_station_id;
END; $$ LANGUAGE plpgsql;

SELECT s.station_id, s.station_name, l.*
FROM stations s, LATERAL station_load(s.station_id) l
ORDER BY s.station_id;

-- Exercise 7.2: top_members
CREATE OR REPLACE FUNCTION top_members(p_limit INT DEFAULT 3)
RETURNS TABLE (member_name VARCHAR, rental_cnt INT, total_spent NUMERIC) AS $$
BEGIN
    RETURN QUERY
    SELECT m.full_name,
           COUNT(r.rental_id)::INT,
           COALESCE(SUM(r.fee), 0)
    FROM members m
    LEFT JOIN rentals r ON r.member_id = m.member_id
    GROUP BY m.member_id, m.full_name
    ORDER BY COALESCE(SUM(r.fee), 0) DESC, m.member_id
    LIMIT p_limit;
END; $$ LANGUAGE plpgsql;

SELECT * FROM top_members();
SELECT * FROM top_members(6);

-- Exercise 7.3: rental_invoice (depends on CURRENT_DATE -> STABLE, not IMMUTABLE)
CREATE OR REPLACE FUNCTION rental_invoice(p_rental_id INT)
RETURNS TABLE (member_name VARCHAR, bike_model VARCHAR, days_cnt INT,
               amount_owed NUMERIC, status VARCHAR) AS $$
BEGIN
    RETURN QUERY
    SELECT m.full_name::VARCHAR,
           b.model::VARCHAR,
           (COALESCE(r.end_date, CURRENT_DATE) - r.start_date)::INT,
           ROUND((COALESCE(r.end_date, CURRENT_DATE) - r.start_date) * b.daily_rate, 2),
           (CASE WHEN r.end_date IS NULL THEN 'OPEN' ELSE 'CLOSED' END)::VARCHAR
    FROM rentals r
    JOIN members m ON m.member_id = r.member_id
    JOIN bikes b   ON b.bike_id = r.bike_id
    WHERE r.rental_id = p_rental_id;
END; $$ LANGUAGE plpgsql STABLE;

SELECT * FROM rental_invoice(11);
SELECT * FROM rental_invoice(19);

-- Exercise 7.4: city_report and its overload
CREATE OR REPLACE FUNCTION city_report(
    p_city VARCHAR,
    OUT member_cnt INT,
    OUT rental_cnt INT,
    OUT revenue NUMERIC)
AS $$
BEGIN
    SELECT COUNT(DISTINCT m.member_id), COUNT(r.rental_id), COALESCE(SUM(r.fee), 0)
    INTO member_cnt, rental_cnt, revenue
    FROM members m
    LEFT JOIN rentals r ON r.member_id = m.member_id
    WHERE m.city = p_city;
END; $$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION city_report(
    p_city VARCHAR,
    p_from_date DATE,
    OUT member_cnt INT,
    OUT rental_cnt INT,
    OUT revenue NUMERIC)
AS $$
BEGIN
    SELECT COUNT(DISTINCT m.member_id), COUNT(r.rental_id), COALESCE(SUM(r.fee), 0)
    INTO member_cnt, rental_cnt, revenue
    FROM members m
    LEFT JOIN rentals r ON r.member_id = m.member_id
                       AND r.start_date >= p_from_date      -- condition in ON
    WHERE m.city = p_city;
END; $$ LANGUAGE plpgsql;

SELECT * FROM city_report('Almaty');
SELECT * FROM city_report('Almaty', DATE '2025-01-01');

-- Experiment: the same date condition placed in WHERE instead of ON
SELECT COUNT(DISTINCT m.member_id) AS member_cnt,
       COUNT(r.rental_id)          AS rental_cnt,
       COALESCE(SUM(r.fee), 0)     AS revenue
FROM members m
LEFT JOIN rentals r ON r.member_id = m.member_id
WHERE m.city = 'Almaty'
  AND r.start_date >= DATE '2025-01-01';                    -- member_cnt = 2 (wrong)
