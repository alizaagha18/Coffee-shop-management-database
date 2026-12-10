# Coffee Shop Management System

CS341 Database Systems – Course Project (Fall 2026)

An OLTP system for a multi-branch coffee business. It handles order taking and payment, each branch's daily stock sheet, employees, the menu, and daily and monthly balance reports. The design is based on an interview with the manager of ARK Coffee, Karachi, and uses the AFL Coffee menu.

**Team:** Aliza Samreen Agha · Syeda Fatima Batool · Laiba Irfan

---

## Tech stack

| Layer | Technology |
| --- | --- |
| Frontend | React (Vite) |
| Backend | Node.js + Express |
| Database | PostgreSQL, hosted on Supabase |
| DB driver | `pg` (node-postgres) |

React talks to the Express backend through REST API calls. Express runs SQL against PostgreSQL with `pg`. All business logic lives in plain SQL: tables, views, stored procedures and triggers. Supabase is used only as a hosted PostgreSQL database; we do not use `supabase-js`.

---

## Repository structure

```
.
├── database/
│   ├── database_schema.sql             # all 8 tables, keys and constraints
│   ├── sample_data.sql         # 30 days of test data
│   ├── member1_reports.sql     # day and month: start_day, open_day, close_day, close_month, ...
│   ├── member2_orders.sql      # orders: place_order, add_order_item, settle_order, cancel_order, ...
│   └── member3_stock.sql       # stock: trg_deduct_stock, add_stock, record_waste, ...
├── docs/
│   ├── updatedERD_coffeeshop.pdf
│   ├── final_schema_coffeeshop.pdf
│   └── AFL_Coffee_Menu.pdf
├── backend/                    # Express API
│   ├── .env.example
│   └── ...
├── frontend/                   # React app
│   └── ...
└── README.md
```

---

## Database

### Tables (8)

| Table | Kind | Primary key | Holds |
| --- | --- | --- | --- |
| `location` | Entity | `location_id` | Each branch or kiosk and its manager |
| `employee` | Entity | `employee_id` | Staff, role, salary, shift and branch |
| `customer` | Entity | `customer_id` | Delivery and pick-up customers, stored once |
| `menu_item` | Entity | `item_id` | The full menu, with Small and Large prices |
| `orders` | Entity | `order_id` | Each order and its payment |
| `report` | Entity | `report_id` | Each branch's Daily and Monthly balance |
| `order_item` | Associative (Orders M:N Menu_Item) | `order_id, item_id, size` | The items in each order |
| `location_inventory` | Associative (Location M:N Menu_Item) | `location_id, item_id, stock_date` | Each branch's daily stock sheet |

The ERD and relational schema are final; see `docs/`. Changes since Milestone 1, the full workflow and the known limitations are written up in the report.

### SQL objects

| Owner | Procedures | Triggers | Views |
| --- | --- | --- | --- |
| Member 1 | `start_day`, `open_day`, `close_day`, `close_month` | `trg_refund_check` | `v_daily_sales` |
| Member 2 | `place_order`, `add_order_item`, `settle_order`, `cancel_order` | `trg_update_order_total`, `trg_lock_settled_order` | `v_running_orders` |
| Member 3 | `add_stock`, `record_waste`, `set_availability` | `trg_deduct_stock` | `v_stock_today`, `v_best_sellers` |

### Running the SQL

In the Supabase dashboard, open **SQL Editor** and run the files in this order:

1. `database/database_schema.sql` – creates the 8 empty tables. **It deletes all existing tables and data first.**
2. `database/sample_data.sql` – fills them with test data. Also resets all data when re-run.
3. `database/member1_reports.sql`
4. `database/member2_orders.sql`
5. `database/member3_stock.sql`

Optional: run `database/test_cases.sql` to test edge cases and refund procedures.

### About the sample data

- 3 branches, 16 employees (1 manager and 3–4 cashiers and baristas per branch, plus an admin), 15 customers, the 27-item menu.
- About 30 days of orders plus today, with daily stock sheets and Daily reports. Today's report is still open, and there is no Monthly report yet, so `close_day` and `close_month` can be shown live.
- Dates are relative to the day the file is run, so the data never goes out of date. Run it during the day: today's orders are dated within the last few hours.
- The numbers change slightly depending on the day it is run. Load it **once** into the shared Supabase database rather than each person loading their own.

---

## How the system works

**Every day, per branch**

1. **Start of day:** `open_day` creates today's report with yesterday's closing balance as the opening balance. `start_day` opens today's stock sheet with yesterday's leftovers. The barista adds new stock.
2. **During the day:** the cashier places an order and adds items (sizes and prices come from the menu). When the customer pays, the order becomes **Settled**: tax is set (Cash 14%, Card 8%, Online 8%) and the items are taken off today's stock. Settled orders cannot be cancelled.
3. **End of day:** the barista records waste. When no orders are still Running, `close_day` saves the day's sales, sets `closing_cash = opening_balance + total_sales`, and records the variance and who closed the day.

**Every 30 days, per branch**

`close_month` saves a Monthly report: last 30 days' sales, salaries (Manager 50,000; Cashier and Barista 35,000; admin not counted) and inventory charges (price − 200 per drink, price − 150 per dessert, sold and wasted). `closing_cash = opening_balance − salaries − inventory charges`, and the next day starts from that balance.

### Exact values used everywhere

| Column | Allowed values |
| --- | --- |
| `orders.order_type` | `Dine-in`, `Delivery`, `Pick-up` |
| `orders.order_status` | `Running`, `Settled`, `Cancelled` |
| `orders.payment_method` | `Cash`, `Card`, `Online` |
| `orders.payment_status` | `Pending`, `Successful`, `Failed`, `Refunded` |
| `order_item.size` | `Small`, `Large` (drinks); `Regular` (desserts) |
| `employee.role` | `Admin`, `Manager`, `Cashier`, `Barista` |
| `report.report_type` | `Daily`, `Monthly` |

---

## Getting started

### Prerequisites

- Node.js (LTS) and npm
- Access to the team's Supabase project (ask the project owner for an invite)

### 1. Clone the repo

```bash
git clone https://github.com/alizaagha18/Coffee-shop-management-database.git
cd Coffee-shop-management-database
```

### 2. Backend

```bash
cd backend
npm install
cp .env.example .env
```

Fill in `backend/.env`:

```
DATABASE_URL=postgresql://postgres.<project-ref>:<password>@<pooler-host>:5432/postgres
PORT=5000
```

Use the **Session pooler** connection string: in Supabase, click **Connect** → **Session pooler**. The direct connection string may not work on IPv4-only networks. The team shares the password privately; never put it in the repo.

Start the server:

```bash
npm start
```

The API runs at `http://localhost:5000`.

### 3. Frontend

In a second terminal:

```bash
cd frontend
npm install
npm run dev
```

The app runs at `http://localhost:5173`.

---

## User roles

Users log in with their employee ID and the last 4 digits of their CNIC. Their role decides which dashboard they see.

| Role | Main screens |
| --- | --- |
| Cashier | New order, running orders, payment, cancel order |
| Manager / Barista | Start of day, stock sheet (add stock, waste, availability), end of day, daily and monthly reports, employees |
| Admin | All of the above for every branch, menu items and prices, all-branch overview |

---

## Team workflow

- Work on your own branch and merge into `main` through a pull request.
- Only Member 1 edits `schema.sql` and `sample_data.sql`. Need a constraint changed? Ask Member 1.
- Keep your SQL in your own file in `database/`. Each file must run cleanly after `schema.sql` and `sample_data.sql`.
- Write and test SQL in the Supabase SQL Editor before calling it from the app.
- Never commit `.env`.

---
