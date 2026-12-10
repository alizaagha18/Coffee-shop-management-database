-- =====================================================================
-- database/member2_orders.sql  (Member 2: orders, order items, payment)
-- Run AFTER schema.sql and sample_data.sql. Safe to run repeatedly.
--
-- Column names this file assumes (check against schema.sql, see README note):
--   employee:           employee_id, cnic, role, status ('Active'), location_id
--   customer:           customer_id, customer_name, customer_phone,
--                       customer_email, delivery_address
--   menu_item:          item_id, category, base_price, large_price
--   orders:             order_id, location_id, employee_id, customer_id,
--                       table_number, order_type, order_status, order_date,
--                       payment_method, payment_status, discount_amount,
--                       tax_percentage, total_amount, amount_paid,
--                       refund_amount, is_refund, cancellation_reason
--   order_item:         order_id, item_id, size, quantity, price
--   location_inventory: location_id, item_id, stock_date, opening_quantity,
--                       sold_quantity, wasted_quantity, is_available
-- =====================================================================

-- ---------------------------------------------------------------------
-- Helper: recalculate one order's total.
-- (sum of quantity x price - discount) x (1 + tax_percentage / 100)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION recalc_order_total(p_order_id INT)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    UPDATE orders o
       SET total_amount = ROUND(
             (COALESCE((SELECT SUM(oi.quantity * oi.price)
                          FROM order_item oi
                         WHERE oi.order_id = o.order_id), 0)
              - COALESCE(o.discount_amount, 0))
             * (1 + COALESCE(o.tax_percentage, 0) / 100.0), 2)
     WHERE o.order_id = p_order_id;
END;
$$;

-- ---------------------------------------------------------------------
-- trg_update_order_total: after any change to ORDER_ITEM, keep the
-- order's total_amount correct.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_update_order_total()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        PERFORM recalc_order_total(OLD.order_id);
        RETURN OLD;
    END IF;
    PERFORM recalc_order_total(NEW.order_id);
    -- if an item was moved to another order, fix the old one too
    IF TG_OP = 'UPDATE' AND OLD.order_id <> NEW.order_id THEN
        PERFORM recalc_order_total(OLD.order_id);
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_update_order_total ON order_item;
CREATE TRIGGER trg_update_order_total
AFTER INSERT OR UPDATE OR DELETE ON order_item
FOR EACH ROW EXECUTE FUNCTION fn_update_order_total();

-- ---------------------------------------------------------------------
-- trg_lock_settled_order: before any change to ORDER_ITEM, refuse it
-- unless the order is still Running.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_lock_settled_order()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    v_status TEXT;
BEGIN
    IF TG_OP IN ('UPDATE', 'DELETE') THEN
        SELECT order_status INTO v_status FROM orders WHERE order_id = OLD.order_id;
        IF v_status IS DISTINCT FROM 'Running' THEN
            RAISE EXCEPTION 'Order % is % and its items can no longer be changed',
                OLD.order_id, COALESCE(v_status, 'missing');
        END IF;
    END IF;
    IF TG_OP IN ('INSERT', 'UPDATE') THEN
        SELECT order_status INTO v_status FROM orders WHERE order_id = NEW.order_id;
        IF v_status IS DISTINCT FROM 'Running' THEN
            RAISE EXCEPTION 'Order % is % and its items can no longer be changed',
                NEW.order_id, COALESCE(v_status, 'missing');
        END IF;
    END IF;
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_lock_settled_order ON order_item;
CREATE TRIGGER trg_lock_settled_order
BEFORE INSERT OR UPDATE OR DELETE ON order_item
FOR EACH ROW EXECUTE FUNCTION fn_lock_settled_order();

-- ---------------------------------------------------------------------
-- place_order: creates a Running / Pending order with total 0.
-- Call: CALL place_order(branch, employee, type, table_no,
--                        name, phone, email, address, NULL);
-- The last (INOUT) argument comes back as the new order_id.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE place_order(
    p_location_id      INT,
    p_employee_id      INT,
    p_order_type       TEXT,
    p_table_number     INT,
    p_customer_name    TEXT,
    p_customer_phone   TEXT,
    p_customer_email   TEXT,
    p_customer_address TEXT,
    INOUT p_order_id   INT DEFAULT NULL
)
LANGUAGE plpgsql AS $$
DECLARE
    v_role        TEXT;
    v_status      TEXT;
    v_emp_loc     INT;
    v_customer_id INT;
    v_address     TEXT;
BEGIN
    -- 1. employee must be Active and work at this branch (Admin: anywhere)
    SELECT role, status, location_id INTO v_role, v_status, v_emp_loc
      FROM employee WHERE employee_id = p_employee_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Employee % does not exist', p_employee_id;
    END IF;
    IF v_status <> 'Active' THEN
        RAISE EXCEPTION 'Employee % is not Active', p_employee_id;
    END IF;
    IF v_role <> 'Admin' AND v_emp_loc <> p_location_id THEN
        RAISE EXCEPTION 'Employee % does not work at branch %', p_employee_id, p_location_id;
    END IF;
    PERFORM 1 FROM location WHERE location_id = p_location_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Branch % does not exist', p_location_id;
    END IF;

    -- 2. type-specific rules
    IF p_order_type NOT IN ('Dine-in', 'Delivery', 'Pick-up') THEN
        RAISE EXCEPTION 'Order type must be Dine-in, Delivery or Pick-up';
    END IF;

    IF p_order_type = 'Dine-in' THEN
        IF p_table_number IS NULL OR p_table_number <= 0 THEN
            RAISE EXCEPTION 'A dine-in order needs a table number';
        END IF;
        v_customer_id := NULL;
    ELSE
        p_table_number := NULL;
        IF p_customer_phone IS NULL OR p_customer_phone !~ '^0[0-9]{10}$' THEN
            RAISE EXCEPTION 'Customer phone must be 11 digits starting with 0';
        END IF;

        SELECT customer_id, delivery_address INTO v_customer_id, v_address
          FROM customer WHERE customer_phone = p_customer_phone;

        IF NOT FOUND THEN
            IF COALESCE(TRIM(p_customer_name), '') = '' THEN
                RAISE EXCEPTION 'New customer: a name is required';
            END IF;
            INSERT INTO customer (customer_name, customer_phone, customer_email, delivery_address)
            VALUES (TRIM(p_customer_name), p_customer_phone,
                    NULLIF(TRIM(p_customer_email), ''),
                    NULLIF(TRIM(p_customer_address), ''))
            RETURNING customer_id, delivery_address INTO v_customer_id, v_address;
        ELSIF COALESCE(TRIM(p_customer_address), '') <> '' THEN
            -- known customer, new address given: update it
            UPDATE customer SET delivery_address = TRIM(p_customer_address)
             WHERE customer_id = v_customer_id
            RETURNING delivery_address INTO v_address;
        END IF;

        IF p_order_type = 'Delivery' AND COALESCE(TRIM(v_address), '') = '' THEN
            RAISE EXCEPTION 'A delivery order needs a customer address';
        END IF;
    END IF;

    -- 3. create the order
    INSERT INTO orders (location_id, employee_id, customer_id, table_number,
                        order_type, order_status, payment_status, order_date,
                        discount_amount, tax_percentage, total_amount,
                        refund_amount, is_refund)
    VALUES (p_location_id, p_employee_id, v_customer_id, p_table_number,
            p_order_type, 'Running', 'Pending', now(),
            0, 0, 0, 0, FALSE)
    RETURNING order_id INTO p_order_id;
END;
$$;

-- ---------------------------------------------------------------------
-- add_order_item: adds (or tops up) one item in a Running order.
-- Call: CALL add_order_item(order_id, item_id, 'Small'|'Large'|'Regular', qty);
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE add_order_item(
    p_order_id INT,
    p_item_id  INT,
    p_size     TEXT,
    p_quantity INT
)
LANGUAGE plpgsql AS $$
DECLARE
    v_status     TEXT;
    v_location   INT;
    v_category   TEXT;
    v_base       NUMERIC;
    v_large      NUMERIC;
    v_price      NUMERIC;
    v_open       INT;
    v_sold       INT;
    v_wasted     INT;
    v_available  BOOLEAN;
    v_held_other INT;
    v_in_order   INT;
BEGIN
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Quantity must be more than 0';
    END IF;

    -- order must be Running (row lock keeps two cashiers from racing)
    SELECT order_status, location_id INTO v_status, v_location
      FROM orders WHERE order_id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order % does not exist', p_order_id;
    END IF;
    IF v_status <> 'Running' THEN
        RAISE EXCEPTION 'Order % is %, items can only be added to a Running order',
            p_order_id, v_status;
    END IF;

    -- size must fit the item; price always comes from MENU_ITEM
    SELECT category, base_price, large_price INTO v_category, v_base, v_large
      FROM menu_item WHERE item_id = p_item_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Menu item % does not exist', p_item_id;
    END IF;

    IF v_category = 'Desserts' THEN
        IF p_size <> 'Regular' THEN
            RAISE EXCEPTION 'Desserts only come in Regular size';
        END IF;
        v_price := v_base;
    ELSE
        IF p_size NOT IN ('Small', 'Large') THEN
            RAISE EXCEPTION 'Drinks come in Small or Large, not %', p_size;
        END IF;
        IF p_size = 'Large' THEN
            IF v_large IS NULL THEN
                RAISE EXCEPTION 'This item has no Large size';
            END IF;
            v_price := v_large;
        ELSE
            v_price := v_base;
        END IF;
    END IF;

    -- today's stock sheet row for this branch (locked so stock checks line up)
    SELECT opening_quantity, sold_quantity, wasted_quantity, is_available
      INTO v_open, v_sold, v_wasted, v_available
      FROM location_inventory
     WHERE location_id = v_location AND item_id = p_item_id
       AND stock_date = CURRENT_DATE
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Item % is not on today''s stock sheet for this branch', p_item_id;
    END IF;
    IF NOT v_available THEN
        RAISE EXCEPTION 'Item % is switched off today', p_item_id;
    END IF;

    -- what the branch's OTHER Running orders already hold (all sizes)
    SELECT COALESCE(SUM(oi.quantity), 0) INTO v_held_other
      FROM order_item oi
      JOIN orders o ON o.order_id = oi.order_id
     WHERE o.location_id = v_location AND o.order_status = 'Running'
       AND o.order_id <> p_order_id AND oi.item_id = p_item_id;

    -- what THIS order already holds of the item (other sizes count too)
    SELECT COALESCE(SUM(quantity), 0) INTO v_in_order
      FROM order_item WHERE order_id = p_order_id AND item_id = p_item_id;

    IF (v_open - v_sold - v_wasted) - v_held_other < v_in_order + p_quantity THEN
        RAISE EXCEPTION 'Not enough stock: % left, % held by other open orders, % already in this order',
            (v_open - v_sold - v_wasted), v_held_other, v_in_order;
    END IF;

    -- same item and size already there: add to its quantity
    INSERT INTO order_item (order_id, item_id, size, quantity, price)
    VALUES (p_order_id, p_item_id, p_size, p_quantity, v_price)
    ON CONFLICT (order_id, item_id, size)
    DO UPDATE SET quantity = order_item.quantity + EXCLUDED.quantity;
END;
$$;

-- ---------------------------------------------------------------------
-- remove_order_item (extra): drop one line from a Running order, or lower
-- its quantity. Call: CALL remove_order_item(order_id, item_id, size, qty);
-- qty >= the line's quantity removes the whole line.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE remove_order_item(
    p_order_id INT,
    p_item_id  INT,
    p_size     TEXT,
    p_quantity INT
)
LANGUAGE plpgsql AS $$
DECLARE
    v_qty INT;
BEGIN
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Quantity must be more than 0';
    END IF;
    PERFORM 1 FROM orders WHERE order_id = p_order_id FOR UPDATE;
    SELECT quantity INTO v_qty FROM order_item
     WHERE order_id = p_order_id AND item_id = p_item_id AND size = p_size;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'That item and size is not in order %', p_order_id;
    END IF;
    -- trg_lock_settled_order refuses both statements if the order is not Running
    IF p_quantity >= v_qty THEN
        DELETE FROM order_item
         WHERE order_id = p_order_id AND item_id = p_item_id AND size = p_size;
    ELSE
        UPDATE order_item SET quantity = quantity - p_quantity
         WHERE order_id = p_order_id AND item_id = p_item_id AND size = p_size;
    END IF;
END;
$$;

-- ---------------------------------------------------------------------
-- apply_discount (extra, for the "apply a discount" button on New order).
-- Call: CALL apply_discount(order_id, amount);
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE apply_discount(
    p_order_id INT,
    p_amount   NUMERIC
)
LANGUAGE plpgsql AS $$
DECLARE
    v_status   TEXT;
    v_subtotal NUMERIC;
BEGIN
    SELECT order_status INTO v_status FROM orders WHERE order_id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order % does not exist', p_order_id;
    END IF;
    IF v_status <> 'Running' THEN
        RAISE EXCEPTION 'Order % is %, a discount can only be set on a Running order',
            p_order_id, v_status;
    END IF;
    IF p_amount IS NULL OR p_amount < 0 THEN
        RAISE EXCEPTION 'Discount cannot be negative';
    END IF;
    SELECT COALESCE(SUM(quantity * price), 0) INTO v_subtotal
      FROM order_item WHERE order_id = p_order_id;
    IF p_amount > v_subtotal THEN
        RAISE EXCEPTION 'Discount (%) is more than the items total (%)', p_amount, v_subtotal;
    END IF;
    UPDATE orders SET discount_amount = p_amount WHERE order_id = p_order_id;
    PERFORM recalc_order_total(p_order_id);
END;
$$;

-- ---------------------------------------------------------------------
-- settle_order: take payment. Setting Settled fires Member 3's
-- trg_deduct_stock; if stock has run out, the whole payment is undone.
-- Call: CALL settle_order(order_id, 'Cash'|'Card'|'Online', amount_given);
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE settle_order(
    p_order_id     INT,
    p_method       TEXT,
    p_amount_given NUMERIC
)
LANGUAGE plpgsql AS $$
DECLARE
    v_status TEXT;
    v_tax    NUMERIC;
    v_total  NUMERIC;
    v_items  INT;
BEGIN
    SELECT order_status INTO v_status FROM orders WHERE order_id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order % does not exist', p_order_id;
    END IF;
    IF v_status <> 'Running' THEN
        RAISE EXCEPTION 'Order % is %, only a Running order can be paid', p_order_id, v_status;
    END IF;

    v_tax := CASE p_method WHEN 'Cash' THEN 14 WHEN 'Card' THEN 8 WHEN 'Online' THEN 8 END;
    IF v_tax IS NULL THEN
        RAISE EXCEPTION 'Payment method must be Cash, Card or Online';
    END IF;

    SELECT COUNT(*) INTO v_items FROM order_item WHERE order_id = p_order_id;
    IF v_items = 0 THEN
        RAISE EXCEPTION 'Order % has no items', p_order_id;
    END IF;

    -- set the rate, then recalculate the total with it
    UPDATE orders SET payment_method = p_method, tax_percentage = v_tax
     WHERE order_id = p_order_id;
    PERFORM recalc_order_total(p_order_id);

    SELECT total_amount INTO v_total FROM orders WHERE order_id = p_order_id;
    IF p_amount_given IS NULL OR p_amount_given < v_total THEN
        -- the exception also rolls back the tax change above
        RAISE EXCEPTION 'Amount given (%) is less than the total (%)',
            COALESCE(p_amount_given, 0), v_total;
    END IF;

    -- Running -> Settled: trg_deduct_stock fires on this UPDATE
    UPDATE orders
       SET amount_paid    = total_amount,
           payment_status = 'Successful',
           order_status   = 'Settled'
     WHERE order_id = p_order_id;
END;
$$;

-- ---------------------------------------------------------------------
-- cancel_order: only a Running order, reason required.
-- Call: CALL cancel_order(order_id, 'reason');
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE cancel_order(
    p_order_id INT,
    p_reason   TEXT
)
LANGUAGE plpgsql AS $$
DECLARE
    v_status TEXT;
BEGIN
    IF COALESCE(TRIM(p_reason), '') = '' THEN
        RAISE EXCEPTION 'A reason is required to cancel an order';
    END IF;
    SELECT order_status INTO v_status FROM orders WHERE order_id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order % does not exist', p_order_id;
    END IF;
    IF v_status <> 'Running' THEN
        RAISE EXCEPTION 'Order % is %, only a Running order can be cancelled',
            p_order_id, v_status;
    END IF;
    UPDATE orders
       SET order_status = 'Cancelled', cancellation_reason = TRIM(p_reason)
     WHERE order_id = p_order_id;
END;
$$;

-- ---------------------------------------------------------------------
-- v_running_orders: open orders, oldest first.
-- minutes_waiting is exact only if orders.order_date is a timestamp.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_running_orders AS
SELECT o.order_id,
       o.location_id,
       o.order_type,
       o.table_number,
       c.customer_name,
       c.customer_phone,
       COALESCE(SUM(oi.quantity), 0)::INT AS item_count,
       o.total_amount,
       FLOOR(EXTRACT(EPOCH FROM (now() - o.order_date::timestamptz)) / 60)::INT
           AS minutes_waiting,
       o.order_date
  FROM orders o
  LEFT JOIN customer   c  ON c.customer_id = o.customer_id
  LEFT JOIN order_item oi ON oi.order_id   = o.order_id
 WHERE o.order_status = 'Running'
 GROUP BY o.order_id, c.customer_name, c.customer_phone
 ORDER BY o.order_date ASC, o.order_id ASC;
