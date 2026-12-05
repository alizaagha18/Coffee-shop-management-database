-- schema.sql : all 10 tables with keys and constraints (PostgreSQL)
-- Entities:            location, employee, customer, menu_item,inventory, orders, report
-- Associative tables:  location_inventory, order_item, location_menu_item
-- Tables are created parent-first, so every foreign key points to a table that already exists. location.manager_id is added at the end
-- with ALTER TABLE because location and employee reference each other.
DROP TABLE IF EXISTS location_menu_item, order_item, location_inventory,
                     report, orders, inventory, menu_item, customer,
                     employee, location CASCADE;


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
    phone              VARCHAR(15)    NOT NULL,
    address            VARCHAR(255),
    emergency_contact  VARCHAR(15),
    role               VARCHAR(10)    NOT NULL
                       CHECK (role IN ('Admin', 'Manager', 'Cashier', 'Barista')),
    salary             NUMERIC(10,2)  NOT NULL CHECK (salary >= 0),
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
    customer_phone    VARCHAR(15)   NOT NULL UNIQUE,   -- used to find a returning customer
    customer_email    VARCHAR(100)  UNIQUE
                      CHECK (customer_email LIKE '%_@_%._%'),
    delivery_address  VARCHAR(255)
);


-- 4. MENU_ITEM : products sold at every branch, one standard price
CREATE TABLE menu_item (
    item_id      SERIAL        PRIMARY KEY,
    item_name    VARCHAR(100)  NOT NULL UNIQUE,
    category     VARCHAR(50)   NOT NULL,
    description  VARCHAR(255),
    base_price   NUMERIC(8,2)  NOT NULL CHECK (base_price > 0)
);


-- 5. INVENTORY : master list of raw materials and supplies
CREATE TABLE inventory (
    inventory_id     SERIAL        PRIMARY KEY,
    product_name     VARCHAR(100)  NOT NULL UNIQUE,
    shelf_life_days  INT           CHECK (shelf_life_days > 0),
    date_added       DATE          NOT NULL DEFAULT CURRENT_DATE,
    unit_price       NUMERIC(10,2) NOT NULL CHECK (unit_price >= 0)
);


-- 6. ORDERS : customer orders with their payment details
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


-- 7. REPORT : daily cash reconciliation per branch
CREATE TABLE report (
    report_id        SERIAL         PRIMARY KEY,
    location_id      INT            NOT NULL REFERENCES location(location_id),
    report_date      DATE           NOT NULL DEFAULT CURRENT_DATE,
    opening_balance  NUMERIC(10,2)  NOT NULL CHECK (opening_balance >= 0),
    closing_cash     NUMERIC(10,2)  CHECK (closing_cash >= 0),
    variance         NUMERIC(10,2),
    comments         VARCHAR(255),
    opened_at        TIMESTAMP      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    closed_at        TIMESTAMP,
    UNIQUE (location_id, report_date),                 -- one report per branch per day
    CHECK (closed_at IS NULL OR closed_at >= opened_at)
);


-- 8. LOCATION_INVENTORY : stock of each inventory item at each branch
--    (resolves Location M:N Inventory)
CREATE TABLE location_inventory (
    location_id        INT            NOT NULL REFERENCES location(location_id),
    inventory_id       INT            NOT NULL REFERENCES inventory(inventory_id),
    unit               VARCHAR(20)    NOT NULL,           -- litres, kg, pieces ...
    quantity           NUMERIC(10,2)  NOT NULL DEFAULT 0 CHECK (quantity >= 0),
    audit_quantity     NUMERIC(10,2)  CHECK (audit_quantity >= 0),
    min_stock_level    NUMERIC(10,2)  NOT NULL DEFAULT 0 CHECK (min_stock_level >= 0),
    variance_quantity  NUMERIC(10,2),                     -- set by trg_inventory_variance
    loss_quantity      NUMERIC(10,2)  NOT NULL DEFAULT 0 CHECK (loss_quantity >= 0),
    last_updated       TIMESTAMP      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (location_id, inventory_id)
);


-- 9. ORDER_ITEM : menu items inside each order
--    (resolves Orders M:N Menu_Item)
CREATE TABLE order_item (
    order_id  INT           NOT NULL REFERENCES orders(order_id) ON DELETE CASCADE,
    item_id   INT           NOT NULL REFERENCES menu_item(item_id),
    quantity  INT           NOT NULL CHECK (quantity > 0),
    price     NUMERIC(8,2)  NOT NULL CHECK (price >= 0),   -- price charged in this order
    PRIMARY KEY (order_id, item_id)
);


-- 10. LOCATION_MENU_ITEM : whether a menu item is available at a branch
--     (resolves Location M:N Menu_Item)
CREATE TABLE location_menu_item (
    location_id   INT      NOT NULL REFERENCES location(location_id),
    item_id       INT      NOT NULL REFERENCES menu_item(item_id),
    is_available  BOOLEAN  NOT NULL DEFAULT TRUE,
    PRIMARY KEY (location_id, item_id)
);


-- Circular reference: each branch's manager is an employee
ALTER TABLE location
    ADD CONSTRAINT fk_location_manager
    FOREIGN KEY (manager_id) REFERENCES employee(employee_id);
