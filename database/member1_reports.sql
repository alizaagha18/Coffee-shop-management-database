-- =====================================================================
-- CS341 Database Systems - Course Project
-- Coffee Shop Management System
-- member1_reports.sql : Member 1 - daily and monthly reports (PostgreSQL)
--
-- Run AFTER database_schema.sql and sample_data.sql.
-- Safe to re-run: every object is replaced, nothing is deleted.
--
-- Contents
--   1. v_daily_sales      view       sales per branch, day and payment method
--   2. start_day          procedure  opens a day's stock sheet with yesterday's leftovers
--   3. open_day           procedure  opens a day's Daily report with yesterday's closing balance
--   4. close_day          procedure  closes the day: total sales, closing cash, variance
--   5. close_month        procedure  30-day close: salaries and inventory charges
--   6. trg_refund_check   trigger    keeps refunds valid
--
-- Start of a day (Member 3's start-of-day screen):
--     CALL open_day(1);          -- branch 1's report, opening = yesterday's closing
--     CALL start_day(1);         -- branch 1's stock sheet, opening = yesterday's leftover
-- End of a day (Member 3's end-of-day screen):
--     CALL close_day(1, 2, 955000);   -- branch 1, closed by employee 2, amount counted
-- Every 30 days (Member 3's monthly screen, after today is closed):
--     CALL close_month(1, 2);         -- branch 1, run by employee 2 (Manager or Admin)
-- To see the results:
--     SELECT * FROM report WHERE location_id = 1 ORDER BY report_date DESC, report_type;
-- =====================================================================


-- =====================================================================
-- 1. v_daily_sales
--    One row per branch, day and payment method: how many orders were
--    paid and how much they brought in (amount paid minus refunds).
--    Only Settled orders count. Used by close_day and the report screens.
-- =====================================================================
CREATE OR REPLACE VIEW v_daily_sales AS
SELECT  o.location_id,
        l.name                                  AS branch,
        o.order_date::date                      AS sale_date,
        o.payment_method,
        COUNT(*)                                AS orders_paid,
        SUM(o.amount_paid - o.refund_amount)    AS sales
FROM    orders o
JOIN    location l ON l.location_id = o.location_id
WHERE   o.order_status = 'Settled'
GROUP BY o.location_id, l.name, o.order_date::date, o.payment_method;


-- =====================================================================
-- 2. start_day(branch, date)
--    Opens a branch's stock sheet for a day. Every item the branch
--    stocked on its last open day is copied with
--        opening_quantity = that day's leftover (opening - sold - wasted)
--    so leftovers always carry over. Items with nothing left start as
--    not available. The barista then adds new stock (Member 3's add_stock).
--    Safe to call twice: rows that already exist for that day are kept.
-- =====================================================================
CREATE OR REPLACE PROCEDURE start_day(p_location_id INT,
                                      p_date        DATE DEFAULT CURRENT_DATE)
LANGUAGE plpgsql
AS $$
DECLARE
    v_prev_date DATE;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM location WHERE location_id = p_location_id) THEN
        RAISE EXCEPTION 'Branch % does not exist', p_location_id;
    END IF;

    -- the branch's last day before p_date (normally yesterday)
    SELECT MAX(stock_date) INTO v_prev_date
    FROM   location_inventory
    WHERE  location_id = p_location_id
    AND    stock_date  < p_date;

    IF v_prev_date IS NULL THEN
        RAISE EXCEPTION 'Branch % has no earlier stock sheet to carry over from', p_location_id;
    END IF;

    INSERT INTO location_inventory (location_id, item_id, stock_date,
                                    opening_quantity, is_available, last_updated)
    SELECT location_id,
           item_id,
           p_date,
           opening_quantity - sold_quantity - wasted_quantity,
           opening_quantity - sold_quantity - wasted_quantity > 0,
           NOW()
    FROM   location_inventory
    WHERE  location_id = p_location_id
    AND    stock_date  = v_prev_date
    ON CONFLICT (location_id, item_id, stock_date) DO NOTHING;
END;
$$;


-- =====================================================================
-- 3. open_day(branch, starting balance, date)
--    Creates the branch's Daily report for the day.
--      opening_balance = the previous day's Monthly closing_cash if the
--                        month was closed that day, otherwise the
--                        previous day's Daily closing_cash
--    The starting balance is only used for a branch's very first day.
--    Refuses if the day is already open, or the previous day was never closed.
-- =====================================================================
CREATE OR REPLACE PROCEDURE open_day(p_location_id      INT,
                                     p_starting_balance NUMERIC DEFAULT NULL,
                                     p_date             DATE    DEFAULT CURRENT_DATE)
LANGUAGE plpgsql
AS $$
DECLARE
    v_prev_date    DATE;
    v_prev_closed  TIMESTAMP;
    v_opening      NUMERIC(12,2);
BEGIN
    IF NOT EXISTS (SELECT 1 FROM location WHERE location_id = p_location_id AND is_active) THEN
        RAISE EXCEPTION 'Branch % does not exist or is not active', p_location_id;
    END IF;

    IF EXISTS (SELECT 1 FROM report
               WHERE location_id = p_location_id AND report_type = 'Daily'
               AND   report_date = p_date) THEN
        RAISE EXCEPTION 'Branch % is already open for %', p_location_id, p_date;
    END IF;

    -- the branch's last Daily report before this day
    SELECT report_date, closed_at INTO v_prev_date, v_prev_closed
    FROM   report
    WHERE  location_id = p_location_id AND report_type = 'Daily'
    AND    report_date < p_date
    ORDER BY report_date DESC
    LIMIT 1;

    IF v_prev_date IS NULL THEN
        -- the branch's very first day: the balance is entered by hand
        IF p_starting_balance IS NULL THEN
            RAISE EXCEPTION 'Branch % has no earlier report: give a starting balance', p_location_id;
        END IF;
        v_opening := p_starting_balance;
    ELSE
        IF v_prev_closed IS NULL THEN
            RAISE EXCEPTION 'Branch %: % was never closed. Run close_day first', p_location_id, v_prev_date;
        END IF;

        -- a Monthly close on that day replaces the Daily closing balance
        SELECT closing_cash INTO v_opening
        FROM   report
        WHERE  location_id = p_location_id AND report_date = v_prev_date
        AND    report_type = 'Monthly';

        IF v_opening IS NULL THEN
            SELECT closing_cash INTO v_opening
            FROM   report
            WHERE  location_id = p_location_id AND report_date = v_prev_date
            AND    report_type = 'Daily';
        END IF;
    END IF;

    INSERT INTO report (location_id, report_type, report_date, opening_balance, opened_at)
    VALUES (p_location_id, 'Daily', p_date, v_opening, NOW());
END;
$$;


-- =====================================================================
-- 4. close_day(branch, employee, amount counted)
--    Closes the branch's open Daily report:
--      total_sales  = that day's sales from v_daily_sales (cash + card + online)
--      closing_cash = opening_balance + total_sales
--      variance     = amount counted - closing_cash
--    A variance over 1,000 either way gets "Needs explanation from staff".
--    Refuses while the branch still has Running orders from that day, or
--    if the employee does not work at the branch (an Admin can close any).
-- =====================================================================
CREATE OR REPLACE PROCEDURE close_day(p_location_id    INT,
                                      p_employee_id    INT,
                                      p_amount_counted NUMERIC)
LANGUAGE plpgsql
AS $$
DECLARE
    v_report_id  INT;
    v_date       DATE;
    v_opening    NUMERIC(12,2);
    v_sales      NUMERIC(12,2);
    v_closing    NUMERIC(12,2);
    v_variance   NUMERIC(12,2);
    v_running    INT;
BEGIN
    -- the employee must be Active and work at this branch (Admin: any branch)
    IF NOT EXISTS (SELECT 1 FROM employee
                   WHERE employee_id = p_employee_id AND status = 'Active'
                   AND  (location_id = p_location_id OR role = 'Admin')) THEN
        RAISE EXCEPTION 'Employee % cannot close branch %', p_employee_id, p_location_id;
    END IF;

    IF p_amount_counted IS NULL OR p_amount_counted < 0 THEN
        RAISE EXCEPTION 'Enter the amount counted (0 or more)';
    END IF;

    -- the branch's open Daily report
    SELECT report_id, report_date, opening_balance
    INTO   v_report_id, v_date, v_opening
    FROM   report
    WHERE  location_id = p_location_id AND report_type = 'Daily' AND closed_at IS NULL
    ORDER BY report_date DESC
    LIMIT 1;

    IF v_report_id IS NULL THEN
        RAISE EXCEPTION 'Branch % has no open day to close. Run open_day first', p_location_id;
    END IF;

    -- every order must be paid or cancelled before the day ends
    SELECT COUNT(*) INTO v_running
    FROM   orders
    WHERE  location_id = p_location_id AND order_status = 'Running'
    AND    order_date::date <= v_date;

    IF v_running > 0 THEN
        RAISE EXCEPTION 'Branch % still has % Running order(s). Settle or cancel them first',
                        p_location_id, v_running;
    END IF;

    SELECT COALESCE(SUM(sales), 0) INTO v_sales
    FROM   v_daily_sales
    WHERE  location_id = p_location_id AND sale_date = v_date;

    v_closing  := v_opening + v_sales;
    v_variance := p_amount_counted - v_closing;

    UPDATE report
    SET    total_sales  = v_sales,
           closing_cash = v_closing,
           variance     = v_variance,
           comments     = CASE WHEN ABS(v_variance) > 1000 THEN 'Needs explanation from staff'
                               WHEN v_variance <> 0        THEN 'Minor difference'
                          END,
           closed_by    = p_employee_id,
           closed_at    = GREATEST(NOW(), opened_at)
    WHERE  report_id = v_report_id;
END;
$$;


-- =====================================================================
-- 5. close_month(branch, employee, date)
--    Every 30 days, per branch. Saves a Monthly report for the day:
--      opening_balance   = that day's Daily closing_cash
--      total_sales       = sales of the last 30 days (shown for profit only,
--                          NOT added again: the daily closings include it)
--      salary_expense    = Active Manager, Cashiers and Baristas of the branch
--                          (the Admin is not counted)
--      inventory_expense = sold items:   (line price - 200) per drink,
--                                        (line price - 150) per dessert
--                        + wasted items: (menu price - 200 / - 150) each
--      closing_cash      = opening_balance - salary_expense - inventory_expense
--    The next open_day starts from this closing_cash.
--    Refuses if the day is not closed yet, if the branch already had a
--    monthly close in the last 30 days, or if the employee is not that
--    branch's Manager or an Admin.
-- =====================================================================
CREATE OR REPLACE PROCEDURE close_month(p_location_id INT,
                                        p_employee_id INT,
                                        p_date        DATE DEFAULT CURRENT_DATE)
LANGUAGE plpgsql
AS $$
DECLARE
    v_from        DATE := p_date - 29;          -- 30 days, p_date included
    v_opening     NUMERIC(12,2);
    v_day_closed  TIMESTAMP;
    v_last_month  DATE;
    v_sales       NUMERIC(12,2);
    v_salaries    NUMERIC(12,2);
    v_sold_cost   NUMERIC(12,2);
    v_waste_cost  NUMERIC(12,2);
    v_closing     NUMERIC(12,2);
BEGIN
    IF NOT EXISTS (SELECT 1 FROM employee
                   WHERE employee_id = p_employee_id AND status = 'Active'
                   AND  (role = 'Admin' OR (role = 'Manager' AND location_id = p_location_id))) THEN
        RAISE EXCEPTION 'Only branch %''s Manager or an Admin can close the month', p_location_id;
    END IF;

    -- the day must be closed first; its closing is the month's starting point
    SELECT closing_cash, closed_at INTO v_opening, v_day_closed
    FROM   report
    WHERE  location_id = p_location_id AND report_type = 'Daily' AND report_date = p_date;

    IF v_day_closed IS NULL THEN
        RAISE EXCEPTION 'Branch %: close % with close_day before closing the month',
                        p_location_id, p_date;
    END IF;

    -- one monthly close per 30 days, so nothing is subtracted twice
    SELECT MAX(report_date) INTO v_last_month
    FROM   report
    WHERE  location_id = p_location_id AND report_type = 'Monthly'
    AND    report_date > p_date - 30;

    IF v_last_month IS NOT NULL THEN
        RAISE EXCEPTION 'Branch % already had a monthly close on %. Next one from %',
                        p_location_id, v_last_month, v_last_month + 30;
    END IF;

    -- sales of the last 30 days
    SELECT COALESCE(SUM(sales), 0) INTO v_sales
    FROM   v_daily_sales
    WHERE  location_id = p_location_id AND sale_date BETWEEN v_from AND p_date;

    -- salaries
    SELECT COALESCE(SUM(salary), 0) INTO v_salaries
    FROM   employee
    WHERE  location_id = p_location_id AND status = 'Active'
    AND    role IN ('Manager', 'Cashier', 'Barista');

    -- inventory charge for items sold
    SELECT COALESCE(SUM(GREATEST(oi.price - CASE WHEN m.category = 'Desserts' THEN 150 ELSE 200 END, 0)
                        * oi.quantity), 0)
    INTO   v_sold_cost
    FROM   order_item oi
    JOIN   orders o    ON o.order_id = oi.order_id
    JOIN   menu_item m ON m.item_id  = oi.item_id
    WHERE  o.location_id = p_location_id AND o.order_status = 'Settled'
    AND    o.order_date::date BETWEEN v_from AND p_date;

    -- inventory charge for items wasted (no size on waste: menu price)
    SELECT COALESCE(SUM(GREATEST(m.base_price - CASE WHEN m.category = 'Desserts' THEN 150 ELSE 200 END, 0)
                        * li.wasted_quantity), 0)
    INTO   v_waste_cost
    FROM   location_inventory li
    JOIN   menu_item m ON m.item_id = li.item_id
    WHERE  li.location_id = p_location_id
    AND    li.stock_date BETWEEN v_from AND p_date;

    v_closing := v_opening - v_salaries - v_sold_cost - v_waste_cost;

    INSERT INTO report (location_id, closed_by, report_type, report_date, opening_balance,
                        total_sales, salary_expense, inventory_expense, closing_cash,
                        comments, opened_at, closed_at)
    VALUES (p_location_id, p_employee_id, 'Monthly', p_date, v_opening,
            v_sales, v_salaries, v_sold_cost + v_waste_cost, v_closing,
            format('30 days %s to %s. Profit: %s', v_from, p_date,
                   v_sales - v_salaries - v_sold_cost - v_waste_cost),
            v_day_closed, GREATEST(NOW(), v_day_closed));
END;
$$;


-- =====================================================================
-- 6. trg_refund_check (BEFORE UPDATE of refund_amount on orders)
--    When a refund is entered (refund_amount set above 0):
--      * sets is_refund = TRUE and payment_status = 'Refunded'
--      * refuses it if the order is not Settled,
--      * refuses it if it is more than the amount paid,
--      * refuses it if that day's Daily report is already closed
--        (refunds only on the same day, so saved reports stay correct)
--    Setting refund_amount back to 0 undoes the refund the same way.
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_refund_check() RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.refund_amount < 0 THEN
        RAISE EXCEPTION 'Refund cannot be negative';
    END IF;

    IF EXISTS (SELECT 1 FROM report
               WHERE location_id = NEW.location_id AND report_type = 'Daily'
               AND   report_date = NEW.order_date::date AND closed_at IS NOT NULL) THEN
        RAISE EXCEPTION 'Order %: % is already closed, so its refunds cannot change',
                        NEW.order_id, NEW.order_date::date;
    END IF;

    IF NEW.refund_amount > 0 THEN
        IF NEW.order_status <> 'Settled' THEN
            RAISE EXCEPTION 'Order % is not paid (Settled), so it cannot be refunded', NEW.order_id;
        END IF;
        IF NEW.refund_amount > NEW.amount_paid THEN
            RAISE EXCEPTION 'Refund % is more than the % paid for order %',
                            NEW.refund_amount, NEW.amount_paid, NEW.order_id;
        END IF;
        NEW.is_refund      := TRUE;
        NEW.payment_status := 'Refunded';
    ELSE
        NEW.is_refund      := FALSE;
        IF NEW.payment_status = 'Refunded' THEN
            NEW.payment_status := 'Successful';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_refund_check ON orders;
CREATE TRIGGER trg_refund_check
BEFORE UPDATE OF refund_amount ON orders
FOR EACH ROW
WHEN (NEW.refund_amount IS DISTINCT FROM OLD.refund_amount)
EXECUTE FUNCTION fn_refund_check();
