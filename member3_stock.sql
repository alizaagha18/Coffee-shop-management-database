CREATE OR REPLACE FUNCTION fn_deduct_stock() RETURNS trigger AS $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT item_id, SUM(quantity) AS qty
    FROM order_item
    WHERE order_id = NEW.order_id
    GROUP BY item_id
  LOOP
    UPDATE location_inventory
       SET sold_quantity = sold_quantity + r.qty,
           last_updated  = now()
     WHERE location_id = NEW.location_id
       AND item_id     = r.item_id
       AND stock_date  = CURRENT_DATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Run start_day first';
    END IF;
  END LOOP;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_deduct_stock ON orders;
CREATE TRIGGER trg_deduct_stock
AFTER UPDATE OF order_status ON orders
FOR EACH ROW
WHEN (OLD.order_status = 'Running' AND NEW.order_status = 'Settled')
EXECUTE FUNCTION fn_deduct_stock();

CREATE OR REPLACE PROCEDURE add_stock(p_location_id int, p_item_id int, p_quantity int)
LANGUAGE plpgsql AS $$
BEGIN
  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'Quantity must be more than 0';
  END IF;

  INSERT INTO location_inventory
    (location_id, item_id, stock_date, opening_quantity,
     sold_quantity, wasted_quantity, is_available, last_updated)
  VALUES
    (p_location_id, p_item_id, CURRENT_DATE, p_quantity, 0, 0, true, now())
  ON CONFLICT (location_id, item_id, stock_date) DO UPDATE
    SET opening_quantity = location_inventory.opening_quantity + p_quantity,
        is_available     = true,
        last_updated     = now();
END;
$$;

CREATE OR REPLACE PROCEDURE record_waste(p_location_id int, p_item_id int, p_quantity int)
LANGUAGE plpgsql AS $$
DECLARE
  v_left int;
BEGIN
  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'Quantity must be more than 0';
  END IF;

  SELECT opening_quantity - sold_quantity - wasted_quantity
    INTO v_left
    FROM location_inventory
   WHERE location_id = p_location_id AND item_id = p_item_id
     AND stock_date = CURRENT_DATE
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No stock row today for this item. Run start_day first';
  END IF;
  IF p_quantity > v_left THEN
    RAISE EXCEPTION 'Waste (%) is more than what is left (%)', p_quantity, v_left;
  END IF;

  UPDATE location_inventory
     SET wasted_quantity = wasted_quantity + p_quantity,
         last_updated    = now()
   WHERE location_id = p_location_id AND item_id = p_item_id
     AND stock_date = CURRENT_DATE;
END;
$$;

CREATE OR REPLACE PROCEDURE set_availability(p_location_id int, p_item_id int, p_available boolean)
LANGUAGE plpgsql AS $$
BEGIN
  UPDATE location_inventory
     SET is_available = p_available,
         last_updated = now()
   WHERE location_id = p_location_id AND item_id = p_item_id
     AND stock_date = CURRENT_DATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No stock row today for this item. Run start_day first';
  END IF;
END;
$$;

CREATE OR REPLACE VIEW v_stock_today AS
SELECT li.location_id,
       li.item_id,
       m.item_name,
       m.category,
       li.opening_quantity AS opening,
       li.sold_quantity    AS sold,
       li.wasted_quantity  AS wasted,
       (li.opening_quantity - li.sold_quantity - li.wasted_quantity) AS stock_left,
       (li.is_available AND
        (li.opening_quantity - li.sold_quantity - li.wasted_quantity) > 0) AS available,
       ((li.opening_quantity - li.sold_quantity - li.wasted_quantity) <= 2) AS low_stock
FROM location_inventory li
JOIN menu_item m ON m.item_id = li.item_id
WHERE li.stock_date = CURRENT_DATE;

CREATE OR REPLACE VIEW v_best_sellers AS
WITH sold AS (
  SELECT o.location_id, oi.item_id, oi.quantity, oi.quantity * oi.price AS sales
  FROM orders o
  JOIN order_item oi ON oi.order_id = o.order_id
  WHERE o.order_status = 'Settled'
    AND o.order_date::date >= CURRENT_DATE - 6
),
agg AS (
  SELECT location_id, item_id, SUM(quantity) AS qty_sold, SUM(sales) AS total_sales
  FROM sold GROUP BY location_id, item_id
  UNION ALL
  SELECT NULL::int, item_id, SUM(quantity), SUM(sales)
  FROM sold GROUP BY item_id
)
SELECT a.location_id,
       a.item_id,
       m.item_name,
       m.category,
       a.qty_sold,
       a.total_sales,
       RANK() OVER (PARTITION BY a.location_id ORDER BY a.qty_sold DESC) AS rank
FROM agg a
JOIN menu_item m ON m.item_id = a.item_id;
