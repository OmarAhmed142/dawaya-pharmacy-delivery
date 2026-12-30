// DB config. Credentials stay on the server only — the frontend never
// sees them. Override with environment variables if needed.
const mysql = require("mysql2/promise");

const CONFIG = {
  host: process.env.DB_HOST || "127.0.0.1",
  port: Number(process.env.DB_PORT || 3306),
  user: process.env.DB_USER || "root",
  password: process.env.DB_PASS || "",
  database: "delivery_pharmacy",
  waitForConnections: true,
  connectionLimit: 10,
  namedPlaceholders: true,
};

module.exports = mysql.createPool(CONFIG);
