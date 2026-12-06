-- schema.sql : all 8 tables with keys and constraints (PostgreSQL)
-- Entities: location, employee, customer, menu_item, orders, report
-- Associative tables:  order_item, location_inventory

-- menu_item is the complete menu, shown on the website and in every shop.
-- location_inventory is the daily stock sheet of each branch: at the
-- start of the day the barista enters how many of each item are
-- available, each order adds to sold_quantity when it is paid (Settled),
-- and at the end of the day stale or wasted items go into wasted_quantity.
-- report holds each branch's Daily and Monthly balance.

-- Tables are created parent-first, so every foreign key points to a
-- table that already exists. location.manager_id is added at the end
-- with ALTER TABLE because location and employee reference each other.

-- the DROP statements below delete all existing tables and data. Only re-run this file when you want a clean database.
DROP TABLE IF EXISTS order_item,
                     location_inventory, report, orders, menu_item,
                     customer, employee, location CASCADE;


-- 1. LOCATION : each branch or kiosk
CREATE TABLE location (
    location_id   SERIAL        PRIMARY KEY,
    name          VARCHAR(100)  NOT NULL,
    address       VARCHAR(255)  NOT NULL,
    branch_no     VARCHAR(20)   NOT NULL UNIQUE,
    manager_id    INT           UNIQUE,      -- FK added after EMPLOYEE exists;
                                             -- UNIQUE: one employee manages at most one branch
    is_active     BOOLEAN       NOT NULL DEFAULT TRUE,
    start_date    DATE          NOT NULL
);


-- 2. EMPLOYEE : staff across all branches
CREATE TABLE employee (
    employee_id        SERIAL         PRIMARY KEY,
    name               VARCHAR(100)   NOT NULL,
    cnic               CHAR(15)       NOT NULL UNIQUE
                       CHECK (cnic ~ '^[0-9]{5}-[0-9]{7}-[0-9]$'),   -- e.g. 42101-1234567-1
    phone              VARCHAR(11)    NOT NULL
                       CHECK (phone ~ '^0[0-9]{10}$'),       -- 11 digits starting with 0, e.g. 03001234567
    address            VARCHAR(255),
    emergency_contact  VARCHAR(15),
    role               VARCHAR(10)    NOT NULL
                       CHECK (role IN ('Admin', 'Manager', 'Cashier', 'Barista')),
    salary             NUMERIC(10,2)  NOT NULL CHECK (salary >= 0),  -- Admin: 0
    shift_start_time   TIME,
    shift_end_time     TIME,
    location_id        INT            NOT NULL REFERENCES location(location_id),
    status             VARCHAR(10)    NOT NULL DEFAULT 'Active'
                       CHECK (status IN ('Active', 'Inactive')),
    join_date          DATE           NOT NULL DEFAULT CURRENT_DATE,
    end_date           DATE,
    CHECK (end_date IS NULL OR end_date >= join_date)
);



-- 3. CUSTOMER : delivery and pick-up customers, stored once
CREATE TABLE customer (
    customer_id       SERIAL        PRIMARY KEY,
    customer_name     VARCHAR(100)  NOT NULL,
    customer_phone    VARCHAR(11)   NOT NULL UNIQUE      -- used to find a returning customer
                      CHECK (customer_phone ~ '^0[0-9]{10}$'),  -- 11 digits starting with 0
    customer_email    VARCHAR(100)  UNIQUE
                      CHECK (customer_email LIKE '%_@_%._%'),
    delivery_address  VARCHAR(255)
);


-- ---------------------------------------------------------------------
-- 4. MENU_ITEM : the complete menu, same at every branch
--    item_id is entered by hand and follows the menu's numbering:
--    1xx Hot Coffees, 2xx Cold Coffees, 3xx Other Drinks, 4xx Desserts
--    Drinks have two sizes: base_price = Small, large_price = Large.
--    Desserts have one serving price: base_price, and large_price is NULL.
-- ---------------------------------------------------------------------
CREATE TABLE menu_item (
    item_id      INT           PRIMARY KEY CHECK (item_id BETWEEN 100 AND 999),
    item_name    VARCHAR(100)  NOT NULL UNIQUE,
    category     VARCHAR(20)   NOT NULL
                 CHECK (category IN ('Hot Coffees', 'Cold Coffees', 'Other Drinks', 'Desserts')),
    description  VARCHAR(255),
    base_price   NUMERIC(8,2)  NOT NULL CHECK (base_price > 0),     -- Small, or the serving price
    large_price  NUMERIC(8,2)  CHECK (large_price > base_price),    -- Large; NULL = one size only
    CHECK (category <> 'Desserts' OR large_price IS NULL)
);


-- 5. ORDERS : customer orders with their payment details
CREATE TABLE orders (
    order_id             SERIAL         PRIMARY KEY,
    location_id          INT            NOT NULL REFERENCES location(location_id),
    employee_id          INT            NOT NULL REFERENCES employee(employee_id),
    customer_id          INT            REFERENCES customer(customer_id),  -- NULL for dine-in
    order_date           TIMESTAMP      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    order_type           VARCHAR(10)    NOT NULL
                         CHECK (order_type IN ('Dine-in', 'Delivery', 'Pick-up')),
    order_status         VARCHAR(10)    NOT NULL DEFAULT 'Running'
                         CHECK (order_status IN ('Running', 'Settled', 'Cancelled')),
    table_number         INT            CHECK (table_number > 0),
    cancellation_reason  VARCHAR(255),
    discount_amount      NUMERIC(10,2)  NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
    tax_percentage       NUMERIC(5,2)   CHECK (tax_percentage BETWEEN 0 AND 100),
                                        -- rate applied at payment: Card 8, Cash 14
    total_amount         NUMERIC(10,2)  NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
    payment_method       VARCHAR(10)
                         CHECK (payment_method IN ('Cash', 'Card', 'Online')),
    payment_status       VARCHAR(10)    NOT NULL DEFAULT 'Pending'
                         CHECK (payment_status IN ('Pending', 'Successful', 'Failed', 'Refunded')),
    amount_paid          NUMERIC(10,2)  CHECK (amount_paid >= 0),
    is_refund            BOOLEAN        NOT NULL DEFAULT FALSE,
    refund_amount        NUMERIC(10,2)  NOT NULL DEFAULT 0 CHECK (refund_amount >= 0),

    -- order type rules
    CONSTRAINT chk_dine_in_table      CHECK (order_type <> 'Dine-in' OR table_number IS NOT NULL),
    CONSTRAINT chk_customer_required  CHECK (order_type = 'Dine-in' OR customer_id IS NOT NULL),
    -- status rules
    CONSTRAINT chk_cancel_reason      CHECK (order_status <> 'Cancelled' OR cancellation_reason IS NOT NULL),
    CONSTRAINT chk_settled_is_paid    CHECK (order_status <> 'Settled'
                                             OR payment_status IN ('Successful', 'Refunded')),
    CONSTRAINT chk_paid_has_details   CHECK (payment_status NOT IN ('Successful', 'Refunded')
                                             OR (payment_method IS NOT NULL AND amount_paid IS NOT NULL
                                                 AND tax_percentage IS NOT NULL)),
    CONSTRAINT chk_refund_le_paid     CHECK (refund_amount = 0 OR refund_amount <= amount_paid)
);


-- 6. REPORT : daily and monthly balance of each branch
--    Daily row   : opening_balance = previous day's closing_cash
--                  closing_cash    = opening_balance + total_sales
--                  variance        = amount counted - closing_cash
--    Monthly row : total_sales     = last 30 days (shown, not added again)
--                  closing_cash    = opening_balance - salary_expense
--                                    - inventory_expense
--    total_sales, closing_cash, variance, closed_by and closed_at stay
--    empty until the day (or month) is closed.
--    Balances may go below zero: that means the branch made a loss.
CREATE TABLE report (
    report_id          SERIAL         PRIMARY KEY,
    location_id        INT            NOT NULL REFERENCES location(location_id),
    closed_by          INT            REFERENCES employee(employee_id),
    report_type        VARCHAR(10)    NOT NULL DEFAULT 'Daily'
                       CHECK (report_type IN ('Daily', 'Monthly')),
    report_date        DATE           NOT NULL DEFAULT CURRENT_DATE,
    opening_balance    NUMERIC(12,2)  NOT NULL,
    total_sales        NUMERIC(12,2)  CHECK (total_sales >= 0),
    salary_expense     NUMERIC(12,2)  NOT NULL DEFAULT 0 CHECK (salary_expense >= 0),
    inventory_expense  NUMERIC(12,2)  NOT NULL DEFAULT 0 CHECK (inventory_expense >= 0),
    closing_cash       NUMERIC(12,2),
    variance           NUMERIC(12,2),
    comments           VARCHAR(255),
    opened_at          TIMESTAMP      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    closed_at          TIMESTAMP,
    -- one Daily and at most one Monthly report per branch per date
    UNIQUE (location_id, report_date, report_type),
    CHECK (closed_at IS NULL OR closed_at >= opened_at),
    -- a closed report must say who closed it and its results
    CONSTRAINT chk_closed_complete CHECK (closed_at IS NULL
        OR (closed_by IS NOT NULL AND total_sales IS NOT NULL AND closing_cash IS NOT NULL)),
    -- expenses are only subtracted at the monthly close
    CONSTRAINT chk_daily_no_expenses CHECK (report_type = 'Monthly'
        OR (salary_expense = 0 AND inventory_expense = 0))
);


-- 7. ORDER_ITEM : menu items inside each order
--    (resolves Orders M:N Menu_Item)
--    The same drink can appear twice in one order in different sizes,
--    so size is part of the key. Desserts use size 'Regular'.
CREATE TABLE order_item (
    order_id  INT           NOT NULL REFERENCES orders(order_id) ON DELETE CASCADE,
    item_id   INT           NOT NULL REFERENCES menu_item(item_id),
    size      VARCHAR(10)   NOT NULL DEFAULT 'Regular'
              CHECK (size IN ('Small', 'Large', 'Regular')),
    quantity  INT           NOT NULL CHECK (quantity > 0),
    price     NUMERIC(8,2)  NOT NULL CHECK (price >= 0),   -- unit price charged for this size
    PRIMARY KEY (order_id, item_id, size)
);


-- 8. LOCATION_INVENTORY : daily stock sheet of each branch
--    (resolves Location M:N Menu_Item)
--    One row per branch, per menu item, per day:
--      start of day  -> yesterday's leftover carries over (start_day),
--                       then the barista adds new stock and availability
--      during day    -> each Settled (paid) order adds to sold_quantity
--      end of day    -> stale / wasted items go into wasted_quantity
--    Left now = opening_quantity - sold_quantity - wasted_quantity.
--    It is calculated, not stored, so it can never disagree with the
--    three counts. Stock is counted per item, not per size.
--    A branch does not offer an item on a day it has no row for it.
-- ---------------------------------------------------------------------
CREATE TABLE location_inventory (
    location_id       INT        NOT NULL REFERENCES location(location_id),
    item_id           INT        NOT NULL REFERENCES menu_item(item_id),
    stock_date        DATE       NOT NULL DEFAULT CURRENT_DATE,
    opening_quantity  INT        NOT NULL DEFAULT 0 CHECK (opening_quantity >= 0),
    sold_quantity     INT        NOT NULL DEFAULT 0 CHECK (sold_quantity    >= 0),
    wasted_quantity   INT        NOT NULL DEFAULT 0 CHECK (wasted_quantity  >= 0),
    is_available      BOOLEAN    NOT NULL DEFAULT TRUE,
    last_updated      TIMESTAMP  NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (location_id, item_id, stock_date),
    -- cannot sell or waste more than was there at the start of the day
    CONSTRAINT chk_enough_stock CHECK (sold_quantity + wasted_quantity <= opening_quantity)
);


-- ---------------------------------------------------------------------
-- Circular reference: each branch's manager is an employee
-- ---------------------------------------------------------------------
ALTER TABLE location
    ADD CONSTRAINT fk_location_manager
    FOREIGN KEY (manager_id) REFERENCES employee(employee_id);
