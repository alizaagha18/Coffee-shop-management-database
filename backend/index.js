require('dotenv').config();
const express = require('express');
const cors = require('cors');
const pool = require('./db');

const app = express();
app.use(cors());
app.use(express.json());

// quick connection check
app.get('/ping', async (req, res) => {
  try {
    const r = await pool.query('SELECT now()');
    res.json(r.rows[0]);
  } catch (e) { res.status(500).json({ error: e.message }); }
});

app.get('/menu', async (req, res) => {
  try {
    const r = await pool.query(
      `SELECT item_id, item_name, category, base_price, large_price
       FROM menu_item ORDER BY item_id`);
    res.json(r.rows);
  } catch (e) { res.status(500).json({ error: e.message }); }
});

<<<<<<< HEAD
app.use('/api', require('./routes/member3'));

app.listen(process.env.PORT || 5000, () => {
  console.log('API running on port 5000');
});
=======
app.use(require('./routes/auth'));
app.use(require('./routes/orders'));

app.listen(process.env.PORT || 5000, () => console.log('API running'));
>>>>>>> origin/main
