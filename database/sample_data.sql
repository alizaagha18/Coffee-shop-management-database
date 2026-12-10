
-- sample_data.sql : test data for all 8 tables (PostgreSQL)
-- re-run: empties every table and resets the ID counters first.
--
-- What it creates
--   * 3 branches, 16 employees (each branch: 1 manager + 3-4 staff),
--     1 admin with no salary, 15 customers, the 27-item AFL menu
--   * 30 days of orders + today (dates are relative to the day you run
--     it, so the data never goes stale), all following the shared rules:
--       - stock comes off only for Settled orders
--       - past days have no Running orders (every day was closed)
--       - refunds happen on the same day as the order
--       - amount_paid = total_amount for every paid order
--   * a daily stock sheet per branch, item and day; each day opens with at least the previous day's leftover
--   * a Daily report per branch per day; each day opens with the previous day's closing balance. Today is open (not closed yet).
--   * NO Monthly report yet, so close_month can be shown in the demo.
--
-- The orders are random but repeatable (fixed seed), so everyone in the group gets the same data. Run it during the day: today's orders are
-- placed in the last few hours.
-- All people, phone numbers and emails are made up.

TRUNCATE order_item, location_inventory, report, orders, menu_item,
         customer, employee, location
         RESTART IDENTITY CASCADE; --empties all 8 tables and resets the ID counters to 1

SELECT setseed(0.2026); --makes random orders come same each time its executed

-- The order triggers (Member 2's total and lock triggers, Member 3's stock
-- trigger, Member 1's refund trigger) are for the app. This script writes
-- finished, already-paid history directly, so they are switched off while
-- it loads and switched back on at the end.
ALTER TABLE order_item DISABLE TRIGGER USER;
ALTER TABLE orders     DISABLE TRIGGER USER;


-- LOCATION (3 branches). Managers are set after employees exist.
INSERT INTO location (name, address, branch_no, is_active, start_date) VALUES
('Clifton Branch',     'Shop 3, Block 4, Clifton, Karachi',        'B01', TRUE, '2022-03-15'),
('DHA Phase 6 Branch', 'Bukhari Commercial, DHA Phase 6, Karachi',  'B02', TRUE, '2023-08-01'),
('Gulshan Kiosk',      'Block 13-D, Gulshan-e-Iqbal, Karachi',      'B03', TRUE, '2025-02-10');


-- EMPLOYEE (16)
--   Admin: all-access user, no salary (0)
--   Manager: 50,000    Cashier / Barista: 35,000
--   Clifton: 1 manager + 4 staff   DHA: 1 manager + 4 staff
--   Gulshan: 1 manager + 3 active staff (+1 who has left)
INSERT INTO employee (name, cnic, phone, address, emergency_contact, role, salary,
                      shift_start_time, shift_end_time, location_id, status, join_date, end_date) VALUES
-- 1  admin
('Aliza Agha',     '42101-5839201-3', '03001112233', 'House 12, Block 2, PECHS, Karachi',            '03211112233', 'Admin',       0, '09:00', '18:00', 1, 'Active',   '2022-03-01', NULL),
-- 2-4  managers (one per branch)
('Fatima Batool',      '42201-7364519-2', '03002223344', 'Flat 8, Clifton Block 5, Karachi',              '03212223344', 'Manager', 50000, '09:00', '18:00', 1, 'Active',   '2022-03-10', NULL),
('Laiba Irfan',     '42301-1957362-7', '03003334455', 'House 41, DHA Phase 5, Karachi',                '03213334455', 'Manager', 50000, '09:00', '18:00', 2, 'Active',   '2023-07-20', NULL),
('Aleena Aqeel',       '42101-8462093-4', '03004445566', 'House 7, Block 10, Gulshan-e-Iqbal, Karachi',   '03214445566', 'Manager', 50000, '09:00', '18:00', 3, 'Active',   '2025-02-01', NULL),
-- 5-8  cashiers
('Ahmed Raza',      '42201-3058174-9', '03005556677', 'Flat 14, Saddar, Karachi',                      '03215556677', 'Cashier', 35000, '08:00', '17:00', 1, 'Active',   '2023-01-05', NULL),
('Ayesha Arif', '42101-6720385-6', '03006667788', 'House 3, Block 7, Clifton, Karachi',            '03216667788', 'Cashier', 35000, '14:00', '23:00', 1, 'Active',   '2024-04-12', NULL),
('Huzaifa Iqbal',   '42301-4519826-1', '03007778899', 'House 19, Khayaban-e-Ittehad, DHA, Karachi',    '03217778899', 'Cashier', 35000, '08:00', '17:00', 2, 'Active',   '2023-08-01', NULL),
('Mehwish Ali',     '42101-2387640-8', '03008889900', 'Flat 6, Block 13-D, Gulshan-e-Iqbal, Karachi',  '03218889900', 'Cashier', 35000, '08:00', '17:00', 3, 'Active',   '2025-02-10', NULL),
-- 9-12  baristas
('Zayn Malik',      '42201-9174603-5', '03009990011', 'House 28, Block 3, Clifton, Karachi',           '03219990011', 'Barista', 35000, '08:00', '17:00', 1, 'Active',   '2022-06-15', NULL),
('Rabia Anum',      '42301-5602918-2', '03010001122', 'Flat 2, Badar Commercial, DHA, Karachi',        '03220001122', 'Barista', 35000, '14:00', '23:00', 2, 'Active',   '2024-01-08', NULL),
('Imran Khan',      '42101-7038452-6', '03011112233', 'House 50, Block 6, Gulshan-e-Iqbal, Karachi',   '03221112233', 'Barista', 35000, '08:00', '17:00', 3, 'Inactive', '2025-02-10', '2026-10-31'),
('Daniyal Qureshi', '42201-4826179-3', '03012223344', 'Flat 9, Block 13-C, Gulshan-e-Iqbal, Karachi',  '03222223344', 'Barista', 35000, '14:00', '23:00', 3, 'Active',   '2026-11-01', NULL),
-- 13-16  more staff
('Kareena Kapoor',      '42101-3946108-2', '03013334455', 'Flat 21, Clifton Block 8, Karachi',             '03223334455', 'Barista', 35000, '14:00', '23:00', 1, 'Active',   '2025-06-01', NULL),
('Omer Farooq',     '42301-8203517-6', '03014445566', 'House 6, DHA Phase 7, Karachi',                 '03224445566', 'Cashier', 35000, '14:00', '23:00', 2, 'Active',   '2024-09-15', NULL),
('Junaid Iqbal',     '42201-6619045-8', '03015556677', 'Flat 11, Ittehad Commercial, DHA, Karachi',     '03225556677', 'Barista', 35000, '08:00', '17:00', 2, 'Active',   '2025-03-03', NULL),
('Ali Haider',      '42101-1275834-4', '03016667788', 'House 33, Block 13-D, Gulshan-e-Iqbal, Karachi','03226667788', 'Cashier', 35000, '14:00', '23:00', 3, 'Active',   '2025-08-20', NULL);

UPDATE location SET manager_id = 2 WHERE location_id = 1;
UPDATE location SET manager_id = 3 WHERE location_id = 2;
UPDATE location SET manager_id = 4 WHERE location_id = 3;


-- ---------------------------------------------------------------------
-- CUSTOMER (15). Customers 1-11 have a delivery address.
-- ---------------------------------------------------------------------
INSERT INTO customer (customer_name, customer_phone, customer_email, delivery_address) VALUES
('Hamza Munir',    '03331234567', 'hamza.munir@example.com',    'House 14, Street 7, DHA Phase 6, Karachi'),
('Mahnoor Iqbal',   '03001239876', 'mahnoor.iqbal@example.com',   'Flat 302, Clifton Block 2, Karachi'),
('Saad Rehman',     '03214567890', NULL,                           'House B-45, Block 13-D, Gulshan-e-Iqbal, Karachi'),
('Alina Farooq',    '03458765432', 'alina.farooq@example.com',    'House 22, Block 6, PECHS, Karachi'),
('Laiba Farhan',    '03367788990', NULL,                           'Flat 5, Bahadurabad, Karachi'),
('Kamran Akhtar',   '03025556677', 'kamran.akhtar@example.com',   'House 9, Block H, North Nazimabad, Karachi'),
('Zoya Raza',       '03451122334', 'zoya.raza@example.com',       'Flat 12, Clifton Block 9, Karachi'),
('Hassan Mehmood',  '03119988776', 'hassan.m@example.com',        'House 70, DHA Phase 8, Karachi'),
('Areeba Siddiqiue',   '03325566778', 'areeba.sid@example.com',   'House 18, Block 7, Gulshan-e-Iqbal, Karachi'),
('Talha Shahid',  '03004433221', NULL,                           'Flat 4, Tariq Road, Karachi'),
('Maryam Yousuf',   '03216677889', 'maryam.yousuf@example.com',   'House 2, Block 5, Clifton, Karachi'),
('Salman Hassan',      '03111222333', 'salman.h@example.com',      NULL),
('Iqra Saleem',     '03129988776', 'iqra.saleem@example.com',     NULL),
('Bilal Anwar',     '03337788112', NULL,                           NULL),
('Sana Tariq',      '03458899001', 'sana.tariq@example.com',      NULL);


-- ---------------------------------------------------------------------
-- MENU_ITEM (27): the AFL Coffee menu, prices in PKR (excluding tax)
-- Drinks: base_price = Small, large_price = Large.
-- Desserts: base_price = the one standard serving price, no large size.
-- ---------------------------------------------------------------------
INSERT INTO menu_item (item_id, item_name, category, description, base_price, large_price) VALUES
-- Hot Coffees
(101, 'Expresso Yourself',      'Hot Coffees',  'A concentrated shot of espresso with a rich aroma and bold flavour.',                                470,  620),
(102, 'Americano',              'Hot Coffees',  'Espresso diluted with hot water, offering a smooth and balanced coffee experience.',                470,  620),
(103, 'Cup-a-cloud',            'Hot Coffees',  'A classic cappuccino made with espresso, steamed milk and a thick layer of milk foam.',             580,  730),
(104, 'Cafe Latte',             'Hot Coffees',  'A smooth espresso-based coffee mixed with steamed milk and a light layer of foam.',                 580,  730),
(105, 'Spanish Latte',          'Hot Coffees',  'A creamy espresso drink blended with condensed milk for a naturally sweet flavour.',                580,  730),
(107, 'Caramel Latte',          'Hot Coffees',  'Espresso and steamed milk sweetened with caramel syrup.',                                           660,  810),
-- Cold Coffees
(201, 'Iced Pistachio Latte',   'Cold Coffees', 'Espresso and chilled milk blended with rich pistachio flavour and served over ice.',                850, 1000),
(202, 'Vanilla Iced Latte',     'Cold Coffees', 'Espresso mixed with chilled milk, vanilla syrup and ice.',                                          580,  730),
(203, 'Iced Spanish Latte',     'Cold Coffees', 'A chilled espresso drink blended with condensed milk and served over ice.',                         630,  780),
(204, 'Mocha Frost',            'Cold Coffees', 'A refreshing iced mocha made with espresso, chilled milk, and chocolate.',                          690,  840),
(205, 'Iced Caramel Macchiato', 'Cold Coffees', 'Chilled milk layered with espresso and caramel syrup.',                                             700,  850),
(206, 'Midnight Brew',          'Cold Coffees', 'A smooth cold brew coffee steeped in cold water for an extended period, producing a less acidic flavour.', 550, 700),
(207, 'Hazelnut Iced Latte',    'Cold Coffees', 'Espresso and chilled milk blended with sweet hazelnut syrup and ice.',                              700,  850),
-- Other Drinks
(301, 'Classic Hot Chocolate',  'Other Drinks', 'Warm milk combined with rich chocolate for a smooth and comforting drink.',                          690,  840),
(302, 'Iced Chocolate',         'Other Drinks', 'Chilled milk blended with chocolate and served over ice.',                                          600,  750),
(304, 'Iced Matcha Latte',      'Other Drinks', 'Matcha blended with chilled milk and served over ice.',                                             690,  840),
(306, 'Strawberry Milkshake',   'Other Drinks', 'A creamy milkshake blended with fresh strawberry flavour and vanilla ice cream.',                   700,  850),
(307, 'Zesty Spark Lemonade',   'Other Drinks', 'A refreshing fresh lemonade made with freshly squeezed lemon juice, water, and sugar.',             500,  650),
(308, 'Peach Iced Tea',         'Other Drinks', 'Chilled black tea infused with peach flavour and served over ice.',                                 350,  500),
-- Desserts
(401, 'Chocolate Brownie',      'Desserts',     'A rich, fudgy chocolate dessert with a soft centre and a slightly crisp outer layer.',              330, NULL),
(402, 'Chocolate Lava Cake',    'Desserts',     'A warm chocolate cake with a soft exterior and a melted chocolate centre.',                         550, NULL),
(403, 'New York Cheesecake',    'Desserts',     'A creamy baked cheesecake with a buttery biscuit base.',                                            650, NULL),
(404, 'Lotus Cheesecake',       'Desserts',     'A smooth cheesecake topped with Lotus Biscoff spread and biscuit crumbs.',                         650, NULL),
(406, 'Blueberry Muffin',       'Desserts',     'A soft and fluffy muffin filled with sweet blueberries.',                                           400, NULL),
(407, 'Chocolate Chip Cookie',  'Desserts',     'A freshly baked cookie containing chocolate chips with a soft, chewy centre.',                     350, NULL),
(409, 'Cinnamon Roll',          'Desserts',     'Soft baked dough rolled with cinnamon sugar and topped with sweet icing.',                         550, NULL),
(410, 'Tiramiss-u',             'Desserts',     'An Italian dessert made with coffee-soaked sponge layers and creamy mascarpone filling.',          650, NULL);


-- =====================================================================
-- ORDERS AND ORDER_ITEM: 30 days + today, generated
-- =====================================================================

-- Helper lists (temporary, dropped at the end)
-- Who takes orders at each branch (cashiers listed twice = take more orders)
CREATE TEMP TABLE takers (location_id INT, emp INT[]);
INSERT INTO takers VALUES (1, ARRAY[5,6,5,6,2]), (2, ARRAY[7,14,7,14,3]), (3, ARRAY[8,16,8,16,4]);

-- What each branch sells. Best sellers (105, 201, 203, 301, 410) appear
-- twice so they are ordered more often. Gulshan Kiosk has no Strawberry
-- Milkshake (306) or Lava Cake (402).
CREATE TEMP TABLE sells (location_id INT, drinks INT[], desserts INT[]);
INSERT INTO sells VALUES
(1, ARRAY[101,102,103,104,105,105,107,201,201,202,203,203,204,205,206,207,301,301,302,304,306,307,308],
    ARRAY[401,402,403,404,406,407,409,410,410]),
(2, ARRAY[101,102,103,104,105,105,107,201,201,202,203,203,204,205,206,207,301,301,302,304,306,307,308],
    ARRAY[401,402,403,404,406,407,409,410,410]),
(3, ARRAY[101,102,103,104,105,105,107,201,201,202,203,203,204,205,206,207,301,301,302,304,307,308],
    ARRAY[401,403,404,406,407,409,410,410]);

-- Sold out today (none came in), so today's orders never include them
CREATE TEMP TABLE sold_out_today (location_id INT, item_id INT);
INSERT INTO sold_out_today VALUES (1, 406), (2, 409), (3, 404);

-- Orders per branch per day: Clifton is busiest, the kiosk the quietest,
-- weekends are busier. Today: a few orders in the last 3 hours, the two
-- newest per branch still Running.
CREATE TEMP TABLE gen_order AS
SELECT row_number() OVER (ORDER BY o.order_date, o.location_id) AS order_id, o.*
FROM (
    SELECT b.location_id,
           d.day,
           CASE WHEN d.day = CURRENT_DATE
                THEN NOW() - make_interval(mins => (5 + floor(random() * 175))::int)
                ELSE d.day + TIME '08:00' + make_interval(mins => floor(random() * 870)::int)
           END AS order_date,
           random() AS r_type, random() AS r_status, random() AS r_method,
           random() AS r_disc, random() AS r_table, random() AS r_cust, random() AS r_emp,
           random() AS r_lines
    FROM   (SELECT generate_series(CURRENT_DATE - 30, CURRENT_DATE, INTERVAL '1 day')::date AS day) d
    CROSS JOIN (VALUES (1, 18), (2, 15), (3, 9)) AS b(location_id, per_day)
    CROSS JOIN LATERAL generate_series(1,
           CASE WHEN d.day = CURRENT_DATE THEN 6
                WHEN EXTRACT(ISODOW FROM d.day) IN (6, 7) THEN b.per_day + 5
                ELSE b.per_day END) AS n
) o;

INSERT INTO orders (order_id, location_id, employee_id, customer_id, order_date, order_type,
                    order_status, table_number, cancellation_reason, discount_amount,
                    tax_percentage, total_amount, payment_method, payment_status, amount_paid)
SELECT g.order_id,
       g.location_id,
       t.emp[1 + floor(g.r_emp * 5)::int],
       CASE x.order_type
            WHEN 'Delivery' THEN 1  + floor(g.r_cust * 11)::int      -- customers with an address
            WHEN 'Pick-up'  THEN 1  + floor(g.r_cust * 15)::int
       END,
       g.order_date,
       x.order_type,
       x.order_status,
       CASE WHEN x.order_type = 'Dine-in' THEN 1 + floor(g.r_table * 12)::int END,
       CASE WHEN x.order_status = 'Cancelled'
            THEN (ARRAY['Customer changed their mind',
                        'Customer left before the order was ready',
                        'Item unavailable, customer declined alternative'])[1 + floor(g.r_disc * 3)::int]
       END,
       0,
       CASE WHEN x.order_status = 'Settled' THEN CASE x.method WHEN 'Cash' THEN 14 ELSE 8 END END,
       0,
       CASE WHEN x.order_status = 'Settled' THEN x.method END,
       CASE WHEN x.order_status = 'Settled' THEN 'Successful' ELSE 'Pending' END,
       CASE WHEN x.order_status = 'Settled' THEN 0 END              -- set once the total is known
FROM   gen_order g
JOIN   takers t ON t.location_id = g.location_id
CROSS JOIN LATERAL (
       SELECT CASE WHEN g.r_type < 0.55 THEN 'Dine-in'
                   WHEN g.r_type < 0.80 THEN 'Pick-up'
                   ELSE 'Delivery' END AS order_type,
              CASE WHEN g.day = CURRENT_DATE
                        AND g.order_id IN (SELECT order_id FROM gen_order g2
                                           WHERE g2.location_id = g.location_id AND g2.day = CURRENT_DATE
                                           ORDER BY g2.order_date DESC LIMIT 2)
                   THEN 'Running'
                   WHEN g.day < CURRENT_DATE AND g.r_status < 0.03 THEN 'Cancelled'
                   ELSE 'Settled' END AS order_status,
              CASE WHEN g.r_method < 0.45 THEN 'Cash'
                   WHEN g.r_method < 0.80 THEN 'Card'
                   ELSE 'Online' END AS method
) x
ORDER BY g.order_id;

SELECT setval('orders_order_id_seq', (SELECT MAX(order_id) FROM orders));

-- Order lines: 1-3 different items per order. About 65% drinks
-- (60% Small, 40% Large), 35% desserts (Regular). Quantity 1, sometimes 2.
-- The random numbers are drawn once per line into a helper table first,
-- so every line gets its own values.
CREATE TEMP TABLE gen_line AS
SELECT g.order_id, g.location_id, line,
       random() AS r_cat, random() AS r_item, random() AS r_size, random() AS r_qty
FROM   gen_order g
CROSS JOIN LATERAL generate_series(1, 1 + floor(g.r_lines * 3)::int) AS line;

-- Price = the menu price for that size.
INSERT INTO order_item (order_id, item_id, size, quantity, price)
SELECT p.order_id, p.item_id, p.size, p.quantity,
       CASE WHEN p.size = 'Large' THEN m.large_price ELSE m.base_price END
FROM (
    SELECT gl.order_id,
           CASE WHEN gl.r_cat < 0.65
                THEN s.drinks  [1 + floor(gl.r_item * array_length(s.drinks,   1))::int]
                ELSE s.desserts[1 + floor(gl.r_item * array_length(s.desserts, 1))::int]
           END AS item_id,
           CASE WHEN gl.r_cat >= 0.65 THEN 'Regular'
                WHEN gl.r_size < 0.6  THEN 'Small'
                ELSE 'Large' END AS size,
           CASE WHEN gl.r_qty < 0.8 THEN 1 ELSE 2 END AS quantity
    FROM   gen_line gl
    JOIN   sells s ON s.location_id = gl.location_id
) p
JOIN menu_item m ON m.item_id = p.item_id
ON CONFLICT (order_id, item_id, size) DO NOTHING;

-- Today, sold-out items are swapped for a Chocolate Chip Cookie
UPDATE order_item oi
SET    item_id = 407, price = 350
FROM   orders o, sold_out_today so
WHERE  o.order_id = oi.order_id
AND    o.order_date::date = CURRENT_DATE
AND    so.location_id = o.location_id AND so.item_id = oi.item_id
AND    NOT EXISTS (SELECT 1 FROM order_item x
                   WHERE x.order_id = oi.order_id AND x.item_id = 407 AND x.size = 'Regular');
DELETE FROM order_item oi
USING  orders o, sold_out_today so
WHERE  o.order_id = oi.order_id
AND    o.order_date::date = CURRENT_DATE
AND    so.location_id = o.location_id AND so.item_id = oi.item_id;

-- About 6% of paid orders got a 10% discount (e.g. student discount)
UPDATE orders o
SET    discount_amount = ROUND(s.subtotal * 0.10)
FROM  (SELECT order_id, SUM(quantity * price) AS subtotal FROM order_item GROUP BY order_id) s,
       gen_order g
WHERE  s.order_id = o.order_id AND g.order_id = o.order_id
AND    o.order_status = 'Settled' AND g.r_disc < 0.06;

-- Order totals: (items subtotal - discount) x (1 + tax% / 100)
UPDATE orders o
SET    total_amount = ROUND((s.subtotal - o.discount_amount)
                            * (1 + COALESCE(o.tax_percentage, 0) / 100), 2)
FROM  (SELECT order_id, SUM(quantity * price) AS subtotal FROM order_item GROUP BY order_id) s
WHERE  s.order_id = o.order_id;

-- Paid orders: amount_paid = total (the cashier gives back any change)
UPDATE orders SET amount_paid = total_amount WHERE order_status = 'Settled';

-- A few same-day refunds: one dessert from an earlier paid order was refunded
UPDATE orders o
SET    refund_amount  = ROUND(r.price * (1 + o.tax_percentage / 100), 2),
       is_refund      = TRUE,
       payment_status = 'Refunded'
FROM  (SELECT DISTINCT ON (o2.location_id) o2.order_id, oi.price
       FROM   orders o2
       JOIN   order_item oi ON oi.order_id = o2.order_id AND oi.size = 'Regular'
       WHERE  o2.order_status = 'Settled'
       AND    o2.discount_amount = 0
       AND    o2.order_date::date = CURRENT_DATE - 9
       ORDER BY o2.location_id, o2.order_id) r
WHERE  o.order_id = r.order_id;


-- =====================================================================
-- LOCATION_INVENTORY: daily stock sheet, 30 days + today
--   opening_quantity : yesterday's leftover + new stock added that morning
--   sold_quantity    : items in that day's Settled orders (all sizes together)
--   wasted_quantity  : stale desserts thrown away at closing (today: 0 so far)
-- Rule kept: each day's opening is at least the previous day's leftover.
-- =====================================================================

-- Step 1: one row per branch, item and day.
--         opening = sold + wasted + what was left at closing
--         (random waste and leftovers are drawn per row into a helper table)
CREATE TEMP TABLE gen_stock AS
SELECT l.location_id, m.item_id, m.category, d.day,
       random() AS r_waste, random() AS r_left
FROM   location l
CROSS JOIN menu_item m
CROSS JOIN (SELECT generate_series(CURRENT_DATE - 30, CURRENT_DATE, INTERVAL '1 day')::date AS day) d
WHERE  NOT (l.location_id = 3 AND m.item_id IN (306, 402));

INSERT INTO location_inventory (location_id, item_id, stock_date, opening_quantity,
                                sold_quantity, wasted_quantity, is_available, last_updated)
SELECT gs.location_id,
       gs.item_id,
       gs.day,
       sold.qty + w.qty + lft.qty,
       sold.qty,
       w.qty,
       TRUE,
       CASE WHEN gs.day < CURRENT_DATE THEN gs.day + TIME '23:00' ELSE NOW() END
FROM   gen_stock gs
CROSS JOIN LATERAL (
       SELECT COALESCE(SUM(oi.quantity), 0)::int AS qty
       FROM   order_item oi
       JOIN   orders o ON o.order_id = oi.order_id
       WHERE  o.location_id      = gs.location_id
       AND    oi.item_id         = gs.item_id
       AND    o.order_date::date = gs.day
       AND    o.order_status     = 'Settled') sold
CROSS JOIN LATERAL (
       SELECT CASE WHEN gs.category = 'Desserts' AND gs.day < CURRENT_DATE
                   THEN floor(gs.r_waste * 3)::int ELSE 0 END AS qty) w      -- 0-2 stale desserts
CROSS JOIN LATERAL (
       SELECT CASE WHEN gs.category = 'Desserts' THEN floor(gs.r_left * 4)::int    -- 0-3 left
                   ELSE 5 + floor(gs.r_left * 16)::int END AS qty) lft;       -- 5-20 left

-- Step 2: carry leftovers forward, oldest day first. If yesterday's
--         leftover is more than today's opening, today's opening is raised
--         to it (leftover + 0 new stock).
DO $$
BEGIN
    FOR i IN REVERSE 29..0 LOOP
        UPDATE location_inventory cur
        SET    opening_quantity = GREATEST(cur.opening_quantity,
                   prev.opening_quantity - prev.sold_quantity - prev.wasted_quantity)
        FROM   location_inventory prev
        WHERE  prev.location_id = cur.location_id
        AND    prev.item_id     = cur.item_id
        AND    prev.stock_date  = cur.stock_date - 1
        AND    cur.stock_date   = CURRENT_DATE - i;
    END LOOP;
END $$;

-- Step 3: sold out today. Yesterday's leftovers of these items went stale
--         and were thrown away, and nothing new came in today.
UPDATE location_inventory y
SET    wasted_quantity = y.opening_quantity - y.sold_quantity
FROM   sold_out_today so
WHERE  y.location_id = so.location_id AND y.item_id = so.item_id
AND    y.stock_date  = CURRENT_DATE - 1;

UPDATE location_inventory t
SET    opening_quantity = 0, is_available = FALSE
FROM   sold_out_today so
WHERE  t.location_id = so.location_id AND t.item_id = so.item_id
AND    t.stock_date  = CURRENT_DATE;

-- Step 4: running low today, 1 left (yesterday's extras were binned)
CREATE TEMP TABLE low_today (location_id INT, item_id INT);
INSERT INTO low_today VALUES (1, 403), (2, 410), (3, 409);

UPDATE location_inventory y
SET    wasted_quantity = y.wasted_quantity
                         + GREATEST(y.opening_quantity - y.sold_quantity - y.wasted_quantity - 1, 0)
FROM   low_today lt
WHERE  y.location_id = lt.location_id AND y.item_id = lt.item_id
AND    y.stock_date  = CURRENT_DATE - 1;

UPDATE location_inventory t
SET    opening_quantity = t.sold_quantity + 1
FROM   low_today lt
WHERE  t.location_id = lt.location_id AND t.item_id = lt.item_id
AND    t.stock_date  = CURRENT_DATE;

-- Step 5: today's Running orders are not paid yet, so their items are not
--         in sold_quantity. Make sure there is enough stock left to pay for
--         them (raise today's opening by what they hold, where needed).
UPDATE location_inventory t
SET    opening_quantity = t.opening_quantity + GREATEST(h.held - (t.opening_quantity - t.sold_quantity - t.wasted_quantity) + 1, 0)
FROM  (SELECT o.location_id, oi.item_id, SUM(oi.quantity) AS held
       FROM   orders o JOIN order_item oi ON oi.order_id = o.order_id
       WHERE  o.order_status = 'Running'
       GROUP BY o.location_id, oi.item_id) h
WHERE  t.location_id = h.location_id AND t.item_id = h.item_id
AND    t.stock_date  = CURRENT_DATE;


-- =====================================================================
-- REPORT: one Daily row per branch per day
--   First day's opening balance was entered by hand (Clifton 20,000,
--   DHA 15,000, Gulshan 10,000). After that:
--     opening_balance = previous day's closing_cash
--     total_sales     = that day's Settled orders: amount_paid - refund_amount
--     closing_cash    = opening_balance + total_sales
--     variance        = amount counted - closing_cash
--   Today is open: no total, closing, variance or closer yet.
--   No Monthly row yet.
-- =====================================================================
INSERT INTO report (location_id, closed_by, report_type, report_date, opening_balance,
                    total_sales, closing_cash, variance, comments, opened_at, closed_at)
SELECT s.location_id,
       CASE WHEN EXTRACT(DAY FROM s.day)::int % 2 = 0
            THEN l.manager_id
            ELSE (SELECT t.emp[1] FROM takers t WHERE t.location_id = s.location_id) END,
       'Daily',
       s.day,
       s.first_opening + s.sales_before,
       s.sales,
       s.first_opening + s.sales_before + s.sales,
       v.variance,
       CASE WHEN ABS(v.variance) > 1000 THEN 'Needs explanation from staff'
            WHEN v.variance <> 0        THEN 'Minor difference' END,
       s.day + TIME '08:00',
       s.day + TIME '23:00'
FROM (
    SELECT d.location_id, d.day, d.first_opening, d.sales, random() AS r1, random() AS r2,
           COALESCE(SUM(d.sales) OVER (PARTITION BY d.location_id ORDER BY d.day
                    ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0) AS sales_before
    FROM (
        SELECT b.location_id, b.first_opening, dd.day,
               COALESCE((SELECT SUM(o.amount_paid - o.refund_amount)
                         FROM   orders o
                         WHERE  o.location_id = b.location_id
                         AND    o.order_date::date = dd.day
                         AND    o.order_status = 'Settled'), 0) AS sales
        FROM  (VALUES (1, 20000), (2, 15000), (3, 10000)) AS b(location_id, first_opening)
        CROSS JOIN (SELECT generate_series(CURRENT_DATE - 30, CURRENT_DATE - 1, INTERVAL '1 day')::date
                    AS day) dd
    ) d
) s
JOIN location l ON l.location_id = s.location_id
CROSS JOIN LATERAL (
    SELECT CASE
             WHEN s.location_id = 1 AND s.day = CURRENT_DATE - 12 THEN -1500   -- cash short
             WHEN s.location_id = 3 AND s.day = CURRENT_DATE - 5  THEN  1200   -- extra cash
             WHEN s.r1 < 0.2 THEN (floor(s.r2 * 11) - 5) * 10                  -- -50 to +50
             ELSE 0
           END::numeric AS variance) v;

-- Today: open with yesterday's closing balance
INSERT INTO report (location_id, report_type, report_date, opening_balance, opened_at)
SELECT r.location_id, 'Daily', CURRENT_DATE, r.closing_cash,
       LEAST(NOW(), CURRENT_DATE + TIME '08:00')
FROM   report r
WHERE  r.report_type = 'Daily' AND r.report_date = CURRENT_DATE - 1;


-- Clean up the helper lists
DROP TABLE takers, sells, sold_out_today, low_today, gen_order, gen_line, gen_stock;

-- Switch the order triggers back on for the app
ALTER TABLE order_item ENABLE TRIGGER USER;
ALTER TABLE orders     ENABLE TRIGGER USER;
