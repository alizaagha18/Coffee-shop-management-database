
require('dotenv').config();
const { Pool, types } = require('pg');

// Send DATE and TIMESTAMP values exactly as the database stores them
// (e.g. '2026-12-10'), instead of converting them to the laptop's time zone,
// which made report dates show one day early in Pakistan.
types.setTypeParser(1082, (v) => v);   // DATE
types.setTypeParser(1114, (v) => v);   // TIMESTAMP (without time zone)

const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  ssl: { rejectUnauthorized: false },
});

module.exports = pool;
