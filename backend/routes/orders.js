const express = require('express');
const pool = require('../db');
const router = express.Router();

// RAISE EXCEPTION in SQL (P0001) and CHECK failures (23514, e.g. stock ran out
// at payment) are the cashier's mistakes: send them back as 400 with the message.
function fail(res, e) {
  if (e.code === 'P0001') return res.status(400).json({ error: e.message });
  if (e.code === '23514') {
    return res.status(400).json({
      error: 'Not enough stock to complete this payment. Edit the order and try again.',
    });
  }
  console.error(e);
  res.status(500).json({ error: e.message });
}

// GET /menu/available?location_id=1  -> only items that can be sold right now
router.get('/menu/available', async (req, res) => {
  try {
    const r = await pool.query(
      `SELECT m.item_id, m.item_name, m.category, m.base_price, m.large_price,
              (li.opening_quantity - li.sold_quantity - li.wasted_quantity) AS stock_left
         FROM menu_item m
         JOIN location_inventory li
           ON li.item_id = m.item_id AND li.location_id = $1
          AND li.stock_date = CURRENT_DATE
        WHERE li.is_available
          AND li.opening_quantity - li.sold_quantity - li.wasted_quantity > 0
        ORDER BY m.item_id`,
      [req.query.location_id]
    );
    res.json(r.rows);
  } catch (e) { fail(res, e); }
});

// GET /customers/lookup?phone=03001234567
router.get('/customers/lookup', async (req, res) => {
  try {
    const r = await pool.query(
      `SELECT customer_id, customer_name, customer_phone, customer_email,
              delivery_address AS customer_address
         FROM customer WHERE customer_phone = $1`,
      [req.query.phone]
    );
    res.json(r.rows[0] || null);
  } catch (e) { fail(res, e); }
});

// GET /orders/running?location_id=1
router.get('/orders/running', async (req, res) => {
  try {
    const r = await pool.query(
      'SELECT * FROM v_running_orders WHERE location_id = $1',
      [req.query.location_id]
    );
    res.json(r.rows);
  } catch (e) { fail(res, e); }
});

// GET /orders/:id  -> header + items (for the payment and add-items screens)
router.get('/orders/:id', async (req, res) => {
  try {
    const o = await pool.query('SELECT * FROM orders WHERE order_id = $1', [req.params.id]);
    if (o.rowCount === 0) return res.status(404).json({ error: 'Order not found' });
    const items = await pool.query(
      `SELECT oi.item_id, m.item_name, oi.size, oi.quantity, oi.price,
              oi.quantity * oi.price AS line_total
         FROM order_item oi JOIN menu_item m ON m.item_id = oi.item_id
        WHERE oi.order_id = $1 ORDER BY m.item_name, oi.size`,
      [req.params.id]
    );
    res.json({ order: o.rows[0], items: items.rows });
  } catch (e) { fail(res, e); }
});

// POST /orders  -> place_order
router.post('/orders', async (req, res) => {
  const b = req.body;
  try {
    const r = await pool.query(
      'CALL place_order($1, $2, $3, $4, $5, $6, $7, $8, NULL)',
      [b.location_id, b.employee_id, b.order_type, b.table_number || null,
       b.customer_name || null, b.customer_phone || null,
       b.customer_email || null, b.customer_address || null]
    );
    res.status(201).json({ order_id: r.rows[0].p_order_id });
  } catch (e) { fail(res, e); }
});

// POST /orders/:id/items  { item_id, size, quantity } -> add_order_item
router.post('/orders/:id/items', async (req, res) => {
  const { item_id, size, quantity } = req.body;
  try {
    await pool.query('CALL add_order_item($1, $2, $3, $4)',
      [req.params.id, item_id, size, quantity]);
    res.json({ ok: true });
  } catch (e) { fail(res, e); }
});

// POST /orders/:id/items/remove  { item_id, size, quantity } -> remove_order_item
router.post('/orders/:id/items/remove', async (req, res) => {
  const { item_id, size, quantity } = req.body;
  try {
    await pool.query('CALL remove_order_item($1, $2, $3, $4)',
      [req.params.id, item_id, size, quantity || 1]);
    res.json({ ok: true });
  } catch (e) { fail(res, e); }
});

// POST /orders/:id/discount  { amount } -> apply_discount
router.post('/orders/:id/discount', async (req, res) => {
  try {
    await pool.query('CALL apply_discount($1, $2)', [req.params.id, req.body.amount]);
    res.json({ ok: true });
  } catch (e) { fail(res, e); }
});

// POST /orders/:id/settle  { method, amount_given } -> settle_order
router.post('/orders/:id/settle', async (req, res) => {
  const { method, amount_given } = req.body;
  try {
    await pool.query('CALL settle_order($1, $2, $3)', [req.params.id, method, amount_given]);
    const o = await pool.query(
      'SELECT total_amount, tax_percentage FROM orders WHERE order_id = $1', [req.params.id]);
    const total = Number(o.rows[0].total_amount);
    res.json({ ok: true, total, tax_percentage: o.rows[0].tax_percentage,
               change: Number(amount_given) - total });
  } catch (e) { fail(res, e); }
});

// POST /orders/:id/cancel  { reason } -> cancel_order
router.post('/orders/:id/cancel', async (req, res) => {
  try {
    await pool.query('CALL cancel_order($1, $2)', [req.params.id, req.body.reason]);
    res.json({ ok: true });
  } catch (e) { fail(res, e); }
});

module.exports = router;
