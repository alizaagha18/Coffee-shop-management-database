# Coffee Shop Management System

CS341 Database Systems – Course Project (Fall 2026)

An OLTP system for a multi-branch coffee business. It covers order taking, payments, branch inventory, employees, menu availability and daily cash reconciliation. The design is based on an interview with the manager of ARK Coffee, Karachi.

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
│   ├── schema.sql            # all tables, constraints and sample data
│   ├── part1_orders.sql      # orders: view, procedures, triggers
│   ├── part2_payments.sql    # payments and daily report: view, procedures, trigger
│   └── part3_inventory.sql   # inventory and menu: views, procedure, trigger
├── backend/                  # Express API
│   ├── .env.example
│   └── ...
├── frontend/                 # React app
│   └── ...
└── README.md
```

---

## Database

### Tables (10)

**Entities:** LOCATION, EMPLOYEE, CUSTOMER, MENU_ITEM, INVENTORY, ORDERS, REPORT
**Associative tables:** LOCATION_INVENTORY, ORDER_ITEM, LOCATION_MENU_ITEM

Changes since Milestone 1:
- `product_id` removed from INVENTORY
- `ingredients` removed from MENU_ITEM
- PAYMENT merged into ORDERS
- New CUSTOMER table linked to ORDERS through `customer_id` (fixes the 3NF violation from repeating customer details on every order)


### Running the SQL

In the Supabase dashboard, open **SQL Editor** and run the files in this order:

1. `database/schema.sql` (must run first: everything else depends on these tables)
2. `database/part1_orders.sql`
3. `database/part2_payments.sql`
4. `database/part3_inventory.sql`

---

## Getting started

### Prerequisites

- Node.js (LTS) and npm
- Access to the team's Supabase project (ask the project owner for an invite)

### 1. Clone the repo

```bash
git clone <repo-url>
cd <repo-folder>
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

| Role | Main screens |
| --- | --- |
| Cashier | New order, running orders, settle payment, cancel order |
| Manager | Branch inventory and stock audit, employees and shifts, menu availability, cancelled orders, daily cash report |
| Admin | Branches, menu items and prices, all-branch sales, low stock across branches |

Users log in with their employee ID; their role decides which dashboard they see.

---

## Team workflow

- Work on your own branch and merge into `main` through a pull request.
- Only the database owner (Member 1) changes tables in `schema.sql`. Ask them if you need a new column.
- Keep your SQL in your own part file in `database/`.
- Write and test SQL in the Supabase SQL Editor before calling it from the app.
- Never commit `.env`.

---

