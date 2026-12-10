const express = require('express');
const pool = require('../db');
const router = express.Router();

// POST /login  { employee_id, cnic_last4 }
// No password column exists, so the last 4 digits of the CNIC are the check.
router.post('/login', async (req, res) => {
  const { employee_id, cnic_last4 } = req.body;
  if (!employee_id || !/^[0-9]{4}$/.test(String(cnic_last4 || ''))) {
    return res.status(400).json({ error: 'Enter your employee ID and the last 4 digits of your CNIC' });
  }
  try {
    const r = await pool.query(
      `SELECT to_jsonb(e) - 'cnic' - 'salary' AS employee
         FROM employee e
        WHERE e.employee_id = $1
          AND e.status = 'Active'
          AND right(regexp_replace(e.cnic, '[^0-9]', '', 'g'), 4) = $2`,
      [employee_id, String(cnic_last4)]
    );
    if (r.rowCount === 0) {
      return res.status(401).json({ error: 'Wrong employee ID or CNIC digits, or the account is inactive' });
    }
    res.json(r.rows[0].employee);
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

module.exports = router;
