const express = require('express');
const db = require('../db');
const pool = db.pool || db;
const router = express.Router();

const friendly = (e) => {
  if (e.constraint === 'chk_enough_stock') return 'Not enough stock for this change.';
  return e.message;
};
const wrap = (fn) => async (req, res) => {
  try { res.json(await fn(req)); }
  catch (e) { res.status(400).json({ error: friendly(e) }); }
};
const rows = async (sql, params = []) => (await pool.query(sql, params)).rows;
const roleOf = async (employeeId) => {
  const r = await rows('SELECT role, status FROM employee WHERE employee_id = $1', [employeeId]);
  if (!r.length) throw new Error('Unknown employee');
  if (r[0].status !== 'Active') throw new Error('Employee is not Active');
  return r[0].role;
};
const need = async (employeeId, allowed) => {
  const role = await roleOf(employeeId);
  if (!allowed.includes(role)) throw new Error(`${role} cannot do this`);
};
const SALARY = { Admin: 0, Manager: 50000, Cashier: 35000, Barista: 35000 };

router.get('/locations', wrap(() => rows('SELECT * FROM location ORDER BY location_id')));

router.post('/start-day', wrap(async (req) => {
  const { branchId, employeeId, startingBalance } = req.body;
  await need(employeeId, ['Manager', 'Barista', 'Admin']);

  const open = await rows(
    `SELECT 1 FROM report WHERE location_id=$1 AND report_date=CURRENT_DATE AND report_type='Daily'`,
    [branchId]);
  if (!open.length) {
    if (startingBalance !== undefined && startingBalance !== '' && startingBalance !== null)
      await pool.query('CALL open_day($1, $2)', [branchId, startingBalance]);
    else
      await pool.query('CALL open_day($1)', [branchId]);
  }
  await pool.query('CALL start_day($1)', [branchId]);
  return { ok: true, alreadyOpen: open.length > 0 };
}));

router.get('/stock/:branch', wrap((req) =>
  rows(`SELECT * FROM v_stock_today WHERE location_id=$1 ORDER BY item_id`, [req.params.branch])));

router.post('/stock/add', wrap(async (req) => {
  const { branchId, itemId, quantity, employeeId } = req.body;
  await need(employeeId, ['Manager', 'Barista', 'Admin']);
  await pool.query('CALL add_stock($1,$2,$3)', [branchId, itemId, quantity]);
  return { ok: true };
}));

router.post('/stock/waste', wrap(async (req) => {
  const { branchId, itemId, quantity, employeeId } = req.body;
  await need(employeeId, ['Manager', 'Barista', 'Admin']);
  await pool.query('CALL record_waste($1,$2,$3)', [branchId, itemId, quantity]);
  return { ok: true };
}));

router.post('/stock/availability', wrap(async (req) => {
  const { branchId, itemId, available, employeeId } = req.body;
  await need(employeeId, ['Manager', 'Barista', 'Admin']);
  await pool.query('CALL set_availability($1,$2,$3)', [branchId, itemId, available]);
  return { ok: true };
}));

router.post('/close-day', wrap(async (req) => {
  const { branchId, employeeId, amountCounted } = req.body;
  await roleOf(employeeId);
  await pool.query('CALL close_day($1,$2,$3)', [branchId, employeeId, amountCounted]);
  const r = await rows(
    `SELECT * FROM report WHERE location_id=$1 AND report_date=CURRENT_DATE AND report_type='Daily'`,
    [branchId]);
  return r[0];
}));

router.get('/reports/:branch', wrap(async (req) => {
  const type = req.query.type === 'Monthly' ? 'Monthly' : 'Daily';
  const reports = await rows(
    `SELECT * FROM report WHERE location_id=$1 AND report_type=$2
     ORDER BY report_date DESC LIMIT 30`, [req.params.branch, type]);
  const breakdown = type === 'Daily'
    ? await rows(`SELECT * FROM v_daily_sales WHERE location_id=$1 ORDER BY sale_date DESC LIMIT 60`,
                 [req.params.branch])
    : [];
  return { reports, breakdown };
}));

router.post('/close-month', wrap(async (req) => {
  const { branchId, employeeId } = req.body;
  await need(employeeId, ['Manager', 'Admin']);
  await pool.query('CALL close_month($1,$2)', [branchId, employeeId]);
  const r = await rows(
    `SELECT * FROM report WHERE location_id=$1 AND report_date=CURRENT_DATE AND report_type='Monthly'`,
    [branchId]);
  return r[0];
}));

router.get('/menu', wrap(() => rows('SELECT * FROM menu_item ORDER BY item_id')));

router.post('/menu', wrap(async (req) => {
  const { employeeId, item_id, item_name, category, description, base_price, large_price } = req.body;
  await need(employeeId, ['Admin']);
  await pool.query(
    `INSERT INTO menu_item (item_id,item_name,category,description,base_price,large_price)
     VALUES ($1,$2,$3,$4,$5,$6)`,
    [item_id, item_name, category, description || null, base_price, category === 'Desserts' ? null : large_price]);
  return { ok: true };
}));

router.put('/menu/:id', wrap(async (req) => {
  const { employeeId, item_name, description, base_price, large_price } = req.body;
  await need(employeeId, ['Admin']);
  await pool.query(
    `UPDATE menu_item SET item_name=$2, description=$3, base_price=$4, large_price=$5 WHERE item_id=$1`,
    [req.params.id, item_name, description || null, base_price, large_price || null]);
  return { ok: true };
}));

router.get('/employees', wrap((req) =>
  req.query.branch
    ? rows('SELECT employee_id,name,phone,role,salary,shift_start_time,shift_end_time,location_id,status FROM employee WHERE location_id=$1 ORDER BY employee_id', [req.query.branch])
    : rows('SELECT employee_id,name,phone,role,salary,shift_start_time,shift_end_time,location_id,status FROM employee ORDER BY employee_id')));

router.post('/employees', wrap(async (req) => {
  const b = req.body;
  await need(b.employeeId, ['Manager', 'Admin']);
  await pool.query(
    `INSERT INTO employee (name,cnic,phone,address,emergency_contact,role,salary,
                           shift_start_time,shift_end_time,location_id,status,join_date)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,'Active',CURRENT_DATE)`,
    [b.name, b.cnic, b.phone, b.address, b.emergency_contact, b.role, SALARY[b.role],
     b.shift_start_time, b.shift_end_time, b.location_id]);
  return { ok: true };
}));

router.put('/employees/:id', wrap(async (req) => {
  const b = req.body;
  await need(b.employeeId, ['Manager', 'Admin']);
  await pool.query(
    `UPDATE employee SET shift_start_time=$2, shift_end_time=$3, status=$4::varchar,
       end_date = CASE WHEN $4::varchar='Inactive' THEN CURRENT_DATE ELSE NULL END
     WHERE employee_id=$1`,
    [req.params.id, b.shift_start_time, b.shift_end_time, b.status]);
  return { ok: true };
}));

router.get('/admin/overview', wrap(async () => ({
  salesToday: await rows(
    `SELECT location_id, COUNT(*) AS orders,
            COALESCE(SUM(amount_paid - refund_amount),0) AS sales
     FROM orders WHERE order_status='Settled' AND order_date::date = CURRENT_DATE
     GROUP BY location_id ORDER BY location_id`),
  lowStock: await rows(
    `SELECT location_id, item_name, stock_left FROM v_stock_today
     WHERE low_stock ORDER BY location_id, stock_left`),
  bestSellers: await rows(
    `SELECT item_name, qty_sold, total_sales FROM v_best_sellers
     WHERE location_id IS NULL ORDER BY rank LIMIT 5`),
})));

module.exports = router;
