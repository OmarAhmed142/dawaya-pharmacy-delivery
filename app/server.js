// Delivery Pharmacy Management System — backend.
// Clients can register, log in and place orders; pharmacies manage
// inventory and incoming orders.
const express = require("express");
const crypto = require("crypto");
const path = require("path");
const db = require("./db");

const app = express();
app.use(express.json({ limit: "200kb" }));
app.use(express.static(path.join(__dirname, "public")));
// Express 4 does not forward rejected promises from async handlers to the
// error middleware, so wrap every route handler: a database error must
// return a JSON response, never crash the whole server.
for (const method of ["get", "post", "put", "delete"]) {
  const original = app[method].bind(app);
  app[method] = (routePath, ...handlers) => original(routePath, ...handlers.map(
    (h) => (req, res, next) => Promise.resolve(h(req, res, next)).catch(next)));
}

// ---------- auth helpers (scrypt, format: scrypt$N$r$p$saltB64$hashB64) ---
function hashPassword(pw) {
  const salt = crypto.randomBytes(16);
  const hash = crypto.scryptSync(pw, salt, 64, { N: 16384, r: 8, p: 1 });
  return `scrypt$16384$8$1$${salt.toString("base64")}$${hash.toString("base64")}`;
}
function verifyPassword(pw, stored) {
  const [tag, N, r, p, saltB64, hashB64] = stored.split("$");
  if (tag !== "scrypt") return false;
  const hash = crypto.scryptSync(pw, Buffer.from(saltB64, "base64"), 64,
    { N: +N, r: +r, p: +p });
  const storedBuf = Buffer.from(hashB64, "base64");
  return storedBuf.length === hash.length &&
    crypto.timingSafeEqual(hash, storedBuf);
}
async function currentPharmacy(req, res, next) {
  const token = req.cookies?.dpm_token;
  if (!token) return res.status(401).json({ error: "not_authenticated" });
  const [rows] = await db.query(
    `SELECT pa.id account_id, pa.email, p.id pharmacy_id, p.name pharmacy_name
       FROM pharmacy_sessions s
       JOIN pharmacy_accounts pa ON pa.id = s.account_id
       JOIN pharmacies p ON p.id = pa.pharmacy_id
      WHERE s.token_hash = SHA2(?, 256) AND s.expires_at > NOW()`,
    [token]);
  if (!rows.length) return res.status(401).json({ error: "session_expired" });
  req.pharmacy = rows[0];
  next();
}
async function currentClient(req, res, next) {
  const token = req.cookies?.dpm_client_token;
  if (!token) return res.status(401).json({ error: "not_authenticated" });
  const [rows] = await db.query(
    `SELECT c.id client_id, c.name, c.email, c.phone, c.address
       FROM client_sessions s
       JOIN clients c ON c.id = s.client_id
      WHERE s.token_hash = SHA2(?, 256) AND s.expires_at > NOW()`,
    [token]);
  if (!rows.length) return res.status(401).json({ error: "session_expired" });
  req.client = rows[0];
  next();
}
// Tiny cookie parsing (no dependency needed).
function cookies(req) {
  const out = {};
  for (const part of (req.headers.cookie || "").split(";")) {
    const i = part.indexOf("=");
    if (i > -1) out[part.slice(0, i).trim()] = decodeURIComponent(part.slice(i + 1).trim());
  }
  return out;
}
app.use((req, _res, next) => { req.cookies = cookies(req); next(); });

const ID = /^\d{1,10}$/;

// ---------- public API ----------------------------------------------------
app.get("/api/locations", async (_req, res) => {
  const [govs] = await db.query(
    "SELECT g.id, g.name FROM governorates g ORDER BY g.name");
  const [dists] = await db.query(
    "SELECT d.id, d.governorate_id, d.name FROM districts d ORDER BY d.name");
  const byGov = {};
  for (const g of govs) byGov[g.id] = { id: g.id, name: g.name, districts: [] };
  for (const d of dists) if (byGov[d.governorate_id])
    byGov[d.governorate_id].districts.push({ id: d.id, name: d.name });
  res.json(Object.values(byGov));
});

app.get("/api/medicines", async (req, res) => {
  const q = (req.query.q || "").trim()
    .replace(/\\/g, "\\\\").replace(/%/g, "\\%").replace(/_/g, "\\_");
  if (q.length < 2) return res.json([]);
  const [rows] = await db.query(
    `SELECT m.medicine_id, m.name, m.therapeutic_class, m.chemical_class
       FROM medicines m WHERE m.name LIKE ? LIMIT 50`, [`${q}%`]);
  res.json(rows);
});

app.get("/api/medicine/:id", async (req, res) => {
  if (!ID.test(req.params.id)) return res.status(400).json({ error: "bad_id" });
  const [med] = await db.query("SELECT * FROM medicines WHERE medicine_id = ?", [req.params.id]);
  if (!med.length) return res.status(404).json({ error: "not_found" });
  const [subs] = await db.query("SELECT substitute_name FROM medicine_substitutes WHERE medicine_id = ? ORDER BY position", [med[0].medicine_id]);
  const [uses] = await db.query("SELECT use_description FROM medicine_uses WHERE medicine_id = ? ORDER BY position", [med[0].medicine_id]);
  const [ses] = await db.query("SELECT side_effect FROM medicine_side_effects WHERE medicine_id = ? ORDER BY side_effect", [med[0].medicine_id]);
  res.json({ ...med[0], substitutes: subs.map(r => r.substitute_name),
            uses: uses.map(r => r.use_description),
            side_effects: ses.map(r => r.side_effect) });
});

// Core search: governorate + district + medicine -> in-stock pharmacies,
// nearest first. Fallback (documented in docs/README.md): customer-side
// coordinates are the district's sample reference point; pharmacies without
// GPS get distance NULL and are sorted last — the UI says "unknown", it
// does NOT claim to know their position.
app.post("/api/search", async (req, res) => {
  const { governorate_id, district_id, medicine_id } = req.body || {};
  if (!Number.isInteger(governorate_id) || !Number.isInteger(district_id) ||
      !Number.isInteger(medicine_id)) return res.status(400).json({ error: "bad_params" });
  const [ref] = await db.query(
    "SELECT d.reference_lat, d.reference_lng FROM districts d WHERE d.id = ? AND d.governorate_id = ?",
    [district_id, governorate_id]);
  if (!ref.length) return res.status(400).json({ error: "unknown_district" });
  const [med] = await db.query("SELECT medicine_id, name FROM medicines WHERE medicine_id = ?", [medicine_id]);
  if (!med.length) return res.status(404).json({ error: "medicine_not_found" });

  const customerLat = ref[0].reference_lat, customerLng = ref[0].reference_lng;
  const hasRef = customerLat !== null && customerLng !== null;
  // Haversine (km). NULL when either side lacks GPS.
  const h = `6371 * 2 * ASIN(LEAST(1, SQRT(
      POWER(SIN(RADIANS(? - p.latitude)/2), 2) +
      COS(RADIANS(?)) * COS(RADIANS(p.latitude)) *
      POWER(SIN(RADIANS(? - p.longitude)/2), 2))))`;
  const sql = `
    SELECT p.id pharmacy_id, p.name pharmacy, p.phone, p.address,
           p.latitude, p.longitude,
           i.price, i.stock_quantity,
           ${hasRef ? "p.latitude IS NOT NULL AND p.longitude IS NOT NULL" : "FALSE"} AS has_gps,
           CASE WHEN ${hasRef ? `p.latitude IS NOT NULL AND p.longitude IS NOT NULL` : "FALSE"}
             THEN (${h}) END AS distance_km
    FROM pharmacies p
    JOIN pharmacy_inventory i ON i.pharmacy_id = p.id AND i.medicine_id = ?
    WHERE p.district_id = ? AND p.governorate_id = ? AND i.stock_quantity > 0
    ORDER BY (distance_km IS NULL), distance_km ASC
    LIMIT 50`;
  const params = hasRef
    ? [customerLat, customerLat, customerLng, medicine_id, district_id, governorate_id]
    : [medicine_id, district_id, governorate_id];
  const [rows] = await db.query(sql, params);
  const results = rows.map(r => ({ ...r,
    distance: r.distance_km == null ? null : Math.round(r.distance_km * 100) / 100,
    // Preparation time plus travel time; unknown distance uses the
    // district average of 45 minutes.
    estimated_delivery_minutes: r.distance_km == null ? 45
      : Math.min(90, 20 + Math.ceil(r.distance_km * 4)) }));
  res.json({
    medicine: med[0],
    // basis: "district_reference" = documented fallback; "none" = no distance
    basis: hasRef ? "district_reference" : "none",
    has_gps_count: results.filter(r => r.has_gps).length,
    results,
  });
});

// ---------- pharmacy registration / login (immediate activation) --------
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

app.post("/api/pharmacy/register", async (req, res) => {
  const b = req.body || {};
  const name = String(b.name || "").trim();
  const phone = String(b.phone || "").replace(/[\s()-]/g, "");
  const address = String(b.address || "").trim();
  const email = String(b.email || "").trim().toLowerCase();
  const gov = Number(b.governorate_id), dist = Number(b.district_id);
  const lat = b.latitude === "" || b.latitude == null ? null : Number(b.latitude);
  const lng = b.longitude === "" || b.longitude == null ? null : Number(b.longitude);
  if (!name || name.length > 200) return res.status(400).json({ error: "name_required" });
  if (!/^\+?\d{6,15}$/.test(phone)) return res.status(400).json({ error: "phone_invalid" });
  if (!address || address.length > 300) return res.status(400).json({ error: "address_required" });
  if (!EMAIL.test(email)) return res.status(400).json({ error: "email_invalid" });
  if (!Number.isInteger(gov) || !Number.isInteger(dist)) return res.status(400).json({ error: "location_required" });
  if (lat != null && (isNaN(lat) || lat < -90 || lat > 90)) return res.status(400).json({ error: "lat_invalid" });
  if (lng != null && (isNaN(lng) || lng < -180 || lng > 180)) return res.status(400).json({ error: "lng_invalid" });
  if (typeof b.password !== "string" || b.password.length < 8 || b.password.length > 100)
    return res.status(400).json({ error: "password_min_8" });

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();
    const [dup] = await conn.query("SELECT id FROM pharmacies WHERE name = ? FOR UPDATE", [name]);
    if (dup.length) throw Object.assign(new Error("pharmacy_name_taken"), { status: 409 });
    const [edup] = await conn.query("SELECT id FROM pharmacy_accounts WHERE email = ? FOR UPDATE", [email]);
    if (edup.length) throw Object.assign(new Error("email_taken"), { status: 409 });
    const [dcheck] = await conn.query(
      "SELECT d.id, d.governorate_id FROM districts d WHERE d.id = ? FOR UPDATE", [dist]);
    if (!dcheck.length || dcheck[0].governorate_id !== gov)
      throw Object.assign(new Error("bad_district"), { status: 400 });

    const [ins] = await conn.query(
      `INSERT INTO pharmacies (name, phone, address, governorate_id, district_id, latitude, longitude)
       VALUES (?, ?, ?, ?, ?, ?, ?)`,
      [name, phone, address, gov, dist, lat, lng]);
    await conn.query(
      `INSERT INTO pharmacy_accounts (pharmacy_id, email, password_hash)
       VALUES (?, ?, ?)`, [ins.insertId, email, hashPassword(b.password)]);
    await conn.commit();
    res.status(201).json({ pharmacy_id: ins.insertId,
      message: "Pharmacy registered. You can log in immediately — no approval step." });
  } catch (e) {
    await conn.rollback();
    res.status(e.status || 500).json({ error: e.status ? e.message : "register_failed" });
  } finally {
    conn.release();
  }
});

app.post("/api/pharmacy/login", async (req, res) => {
  const email = String((req.body || {}).email || "").trim().toLowerCase();
  const password = String((req.body || {}).password || "");
  if (!EMAIL.test(email) || !password) return res.status(400).json({ error: "bad_credentials" });
  const [rows] = await db.query(
    `SELECT a.id, a.email, a.password_hash, a.pharmacy_id
       FROM pharmacy_accounts a WHERE a.email = ?`, [email]);
  if (!rows.length || !verifyPassword(password, rows[0].password_hash))
    return res.status(401).json({ error: "invalid_credentials" });
  const token = crypto.randomBytes(32).toString("hex");
  const [p] = await db.query(
    "SELECT p.id FROM pharmacies p WHERE p.id = ?", [rows[0].pharmacy_id]);
  if (!p.length) return res.status(404).json({ error: "pharmacy_not_found" });
  await db.query(
    `INSERT INTO pharmacy_sessions (token_hash, account_id, expires_at)
     VALUES (SHA2(?, 256), ?, DATE_ADD(NOW(), INTERVAL 30 DAY))`,
    [token, rows[0].id]);
  res.setHeader("Set-Cookie",
    `dpm_token=${token}; Path=/; HttpOnly; SameSite=Lax; Max-Age=2592000`);
  res.json({ pharmacy_id: rows[0].pharmacy_id });
});

// ---------- pharmacy-protected API (per-pharmacy isolation) ---------------
app.get("/api/pharmacy/me", currentPharmacy, async (req, res) => {
  const [rows] = await db.query(
    `SELECT p.*, g.name governorate, d.name district,
            d.reference_lat district_ref_lat, d.reference_lng district_ref_lng
       FROM pharmacies p
       JOIN governorates g ON g.id = p.governorate_id
       JOIN districts d ON d.id = p.district_id
      WHERE p.id = ?`, [req.pharmacy.pharmacy_id]);
  res.json(rows[0]);
});

app.put("/api/pharmacy/profile", currentPharmacy, async (req, res) => {
  const b = req.body || {};
  const name = String(b.name || "").trim();
  if (name && name.length > 200) return res.status(400).json({ error: "name_invalid" });
  const phone = String(b.phone || "").replace(/[\s()-]/g, "");
  if (!/^\+?\d{6,15}$/.test(phone)) return res.status(400).json({ error: "phone_invalid" });
  const address = String(b.address || "").trim();
  if (!address || address.length > 300) return res.status(400).json({ error: "address_required" });
  const lat = b.latitude == null || b.latitude === "" ? null : Number(b.latitude);
  const lng = b.longitude == null || b.longitude === "" ? null : Number(b.longitude);
  if ((lat != null && (isNaN(lat) || lat < -90 || lat > 90)) ||
      (lng != null && (isNaN(lng) || lng < -180 || lng > 180)))
    return res.status(400).json({ error: "coords_invalid" });
  try {
    await db.query(
      `UPDATE pharmacies SET name = COALESCE(NULLIF(?, ''), name),
         phone = ?, address = ?, latitude = ?, longitude = ? WHERE id = ?`,
      [name, phone, address, lat, lng, req.pharmacy.pharmacy_id]);
  } catch (e) {
    if (e.code === "ER_DUP_ENTRY")
      return res.status(409).json({ error: "pharmacy_name_taken" });
    throw e;
  }
  res.json({ ok: true });
});

// Own inventory only — pharmacy_id comes from the session, never the client.
app.get("/api/pharmacy/inventory", currentPharmacy, async (req, res) => {
  const [rows] = await db.query(
    `SELECT i.medicine_id, i.price, i.stock_quantity, i.last_updated, m.name medicine_name
       FROM pharmacy_inventory i JOIN medicines m ON m.medicine_id = i.medicine_id
      WHERE i.pharmacy_id = ?
      ORDER BY m.name`, [req.pharmacy.pharmacy_id]);
  res.json(rows);
});

app.post("/api/pharmacy/inventory", currentPharmacy, async (req, res) => {
  const { medicine_id, price, stock_quantity } = req.body || {};
  if (!Number.isInteger(medicine_id) || medicine_id < 1) return res.status(400).json({ error: "bad_medicine_id" });
  if (typeof price !== "number" || price < 0 || price > 1e7) return res.status(400).json({ error: "bad_price" });
  if (stock_quantity != null && (!Number.isInteger(stock_quantity) || stock_quantity < 0))
    return res.status(400).json({ error: "bad_stock" });
  const [m] = await db.query("SELECT medicine_id FROM medicines WHERE medicine_id = ?", [medicine_id]);
  if (!m.length) return res.status(404).json({ error: "medicine_not_in_catalog" });
  await db.query(
    `INSERT INTO pharmacy_inventory (pharmacy_id, medicine_id, price, stock_quantity)
     VALUES (?, ?, ?, COALESCE(?, 0))
     ON DUPLICATE KEY UPDATE price = VALUES(price),
       stock_quantity = IF(? IS NULL, stock_quantity, VALUES(stock_quantity))`,
    [req.pharmacy.pharmacy_id, medicine_id, price,
     stock_quantity ?? null, stock_quantity ?? null]);
  res.status(201).json({ ok: true });
});

app.put("/api/pharmacy/inventory/:mid", currentPharmacy, async (req, res) => {
  const { price, stock_quantity } = req.body || {};
  const mid = Number(req.params.mid);
  if (!Number.isInteger(mid)) return res.status(400).json({ error: "bad_medicine_id" });
  if (price != null && (typeof price !== "number" || price < 0 || price > 1e7))
    return res.status(400).json({ error: "bad_price" });
  if (stock_quantity != null && (!Number.isInteger(stock_quantity) || stock_quantity < 0))
    return res.status(400).json({ error: "bad_stock" });
  const [r] = await db.query(
    `UPDATE pharmacy_inventory
        SET price = COALESCE(?, price), stock_quantity = COALESCE(?, stock_quantity)
      WHERE pharmacy_id = ? AND medicine_id = ?`,
    [price ?? null, stock_quantity ?? null, req.pharmacy.pharmacy_id, mid]);
  if (r.affectedRows === 0) return res.status(404).json({ error: "not_in_your_inventory" });
  res.json({ ok: true });
});

app.delete("/api/pharmacy/inventory/:mid", currentPharmacy, async (req, res) => {
  const mid = Number(req.params.mid);
  if (!Number.isInteger(mid)) return res.status(400).json({ error: "bad_medicine_id" });
  const [r] = await db.query(
    "DELETE FROM pharmacy_inventory WHERE pharmacy_id = ? AND medicine_id = ?",
    [req.pharmacy.pharmacy_id, mid]);
  if (!r.affectedRows) return res.status(404).json({ error: "not_found" });
  res.json({ ok: true });
});

app.post("/api/pharmacy/logout", currentPharmacy, async (req, res) => {
  await db.query("DELETE FROM pharmacy_sessions WHERE token_hash = SHA2(?, 256)",
    [req.cookies.dpm_token]);
  res.setHeader("Set-Cookie", "dpm_token=; Path=/; HttpOnly; Max-Age=0");
  res.json({ ok: true });
});

// ---------- client registration / login ----------------------------------
app.post("/api/client/register", async (req, res) => {
  const b = req.body || {};
  const name = String(b.name || "").trim();
  const email = String(b.email || "").trim().toLowerCase();
  const phone = String(b.phone || "").replace(/[\s()-]/g, "");
  const address = String(b.address || "").trim();
  if (!name || name.length > 200) return res.status(400).json({ error: "name_required" });
  if (!EMAIL.test(email)) return res.status(400).json({ error: "email_invalid" });
  if (!/^\+?\d{6,15}$/.test(phone)) return res.status(400).json({ error: "phone_invalid" });
  if (!address || address.length > 300) return res.status(400).json({ error: "address_required" });
  if (typeof b.password !== "string" || b.password.length < 8 || b.password.length > 100)
    return res.status(400).json({ error: "password_min_8" });
  const [dup] = await db.query("SELECT id FROM clients WHERE email = ?", [email]);
  if (dup.length) return res.status(409).json({ error: "email_taken" });
  const [ins] = await db.query(
    `INSERT INTO clients (name, email, phone, address, password_hash)
     VALUES (?, ?, ?, ?, ?)`,
    [name, email, phone, address, hashPassword(b.password)]);
  res.status(201).json({ client_id: ins.insertId,
    message: "Account created. You can log in now." });
});

app.post("/api/client/login", async (req, res) => {
  const email = String((req.body || {}).email || "").trim().toLowerCase();
  const password = String((req.body || {}).password || "");
  if (!EMAIL.test(email) || !password) return res.status(400).json({ error: "bad_credentials" });
  const [rows] = await db.query(
    "SELECT id, name, email, password_hash FROM clients WHERE email = ?", [email]);
  if (!rows.length || !verifyPassword(password, rows[0].password_hash))
    return res.status(401).json({ error: "invalid_credentials" });
  const token = crypto.randomBytes(32).toString("hex");
  await db.query(
    `INSERT INTO client_sessions (token_hash, client_id, expires_at)
     VALUES (SHA2(?, 256), ?, DATE_ADD(NOW(), INTERVAL 30 DAY))`,
    [token, rows[0].id]);
  res.setHeader("Set-Cookie",
    `dpm_client_token=${token}; Path=/; HttpOnly; SameSite=Lax; Max-Age=2592000`);
  res.json({ client_id: rows[0].id, name: rows[0].name });
});

app.get("/api/client/me", currentClient, async (req, res) => {
  res.json(req.client);
});

app.post("/api/client/logout", currentClient, async (req, res) => {
  await db.query("DELETE FROM client_sessions WHERE token_hash = SHA2(?, 256)",
    [req.cookies.dpm_client_token]);
  res.setHeader("Set-Cookie", "dpm_client_token=; Path=/; HttpOnly; Max-Age=0");
  res.json({ ok: true });
});

// ---------- saved cards ----------------------------------------------------
// Only brand + last 4 digits are stored. The full card number and CVV are
// validated in memory and never saved (a real deployment would use a
// payment gateway token instead).
function cardBrand(number) {
  if (/^4/.test(number)) return "Visa";
  if (/^(5[1-5]|2[2-7])/.test(number)) return "Mastercard";
  if (/^3[47]/.test(number)) return "American Express";
  if (/^6/.test(number)) return "Meza / Discover";
  return "Card";
}
function validCardNumber(number) {
  if (!/^\d{13,19}$/.test(number)) return false;
  let sum = 0, double = false;
  for (let i = number.length - 1; i >= 0; i--) {
    let d = +number[i];
    if (double) { d *= 2; if (d > 9) d -= 9; }
    sum += d; double = !double;
  }
  return sum % 10 === 0;
}

app.get("/api/client/cards", currentClient, async (req, res) => {
  const [rows] = await db.query(
    `SELECT id, cardholder_name, brand, last4, exp_month, exp_year, created_at
       FROM client_cards WHERE client_id = ? ORDER BY id DESC`,
    [req.client.client_id]);
  res.json(rows);
});

app.post("/api/client/cards", currentClient, async (req, res) => {
  const b = req.body || {};
  const holder = String(b.cardholder_name || "").trim();
  const number = String(b.card_number || "").replace(/[\s-]/g, "");
  const expMonth = Number(b.exp_month), expYear = Number(b.exp_year);
  const cvv = String(b.cvv || "");
  if (!holder || holder.length > 200) return res.status(400).json({ error: "holder_required" });
  if (!validCardNumber(number)) return res.status(400).json({ error: "card_number_invalid" });
  if (!/^\d{3,4}$/.test(cvv)) return res.status(400).json({ error: "cvv_invalid" });
  const now = new Date();
  if (!Number.isInteger(expMonth) || expMonth < 1 || expMonth > 12 ||
      !Number.isInteger(expYear) || expYear < now.getFullYear() ||
      (expYear === now.getFullYear() && expMonth < now.getMonth() + 1))
    return res.status(400).json({ error: "card_expired" });
  const [ins] = await db.query(
    `INSERT INTO client_cards
       (client_id, cardholder_name, brand, last4, exp_month, exp_year)
     VALUES (?, ?, ?, ?, ?, ?)`,
    [req.client.client_id, holder, cardBrand(number), number.slice(-4),
     expMonth, expYear]);
  res.status(201).json({ card_id: ins.insertId, brand: cardBrand(number),
    last4: number.slice(-4), message: "Card saved (brand and last 4 digits only)." });
});

app.delete("/api/client/cards/:id", currentClient, async (req, res) => {
  const id = Number(req.params.id);
  if (!Number.isInteger(id)) return res.status(400).json({ error: "bad_id" });
  const [r] = await db.query(
    "DELETE FROM client_cards WHERE id = ? AND client_id = ?",
    [id, req.client.client_id]);
  if (!r.affectedRows) return res.status(404).json({ error: "not_found" });
  res.json({ ok: true });
});

// ---------- orders ---------------------------------------------------------
// Cart checkout: items may span pharmacies, so one order is created per
// pharmacy. Each order locks its inventory rows, checks stock, decrements
// it and stores prices at order time — all in one transaction, so the
// totals always match the database prices, never client-sent prices.
app.post("/api/client/orders", currentClient, async (req, res) => {
  const b = req.body || {};
  const rawItems = Array.isArray(b.items) && b.items.length ? b.items
    : [{ pharmacy_id: b.pharmacy_id, medicine_id: b.medicine_id,
         quantity: b.quantity || 1 }];
  const items = rawItems.map((it) => ({
    pharmacy_id: Number(it.pharmacy_id),
    medicine_id: Number(it.medicine_id),
    quantity: Number(it.quantity || 1),
  }));
  const delivery_address = String(b.delivery_address || req.client.address || "").trim();
  const phone = String(b.phone || req.client.phone || "").replace(/[\s()-]/g, "");
  const payment_method = b.payment_method === "card" ? "card" : "cash";
  const card_id = b.card_id == null ? null : Number(b.card_id);
  if (!items.length || items.length > 50) return res.status(400).json({ error: "cart_empty" });
  for (const it of items) {
    if (!Number.isInteger(it.pharmacy_id) || !Number.isInteger(it.medicine_id))
      return res.status(400).json({ error: "bad_params" });
    if (!Number.isInteger(it.quantity) || it.quantity < 1 || it.quantity > 100)
      return res.status(400).json({ error: "bad_quantity" });
  }
  if (!delivery_address || delivery_address.length > 300)
    return res.status(400).json({ error: "address_required" });
  if (!/^\+?\d{6,15}$/.test(phone)) return res.status(400).json({ error: "phone_invalid" });
  if (payment_method === "card" && !Number.isInteger(card_id))
    return res.status(400).json({ error: "card_required" });

  // Merge duplicate cart lines for the same pharmacy + medicine.
  const merged = new Map();
  for (const it of items) {
    const key = it.pharmacy_id + ":" + it.medicine_id;
    if (merged.has(key)) merged.get(key).quantity += it.quantity;
    else merged.set(key, { ...it });
  }
  const byPharmacy = new Map();
  for (const it of merged.values()) {
    if (!byPharmacy.has(it.pharmacy_id)) byPharmacy.set(it.pharmacy_id, []);
    byPharmacy.get(it.pharmacy_id).push(it);
  }

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();
    if (payment_method === "card") {
      const [card] = await conn.query(
        "SELECT id FROM client_cards WHERE id = ? AND client_id = ?",
        [card_id, req.client.client_id]);
      if (!card.length) throw Object.assign(new Error("card_not_found"), { status: 404 });
    }
    const created = [];
    let grandTotal = 0;
    for (const [pharmacy_id, lines] of byPharmacy) {
      const [ph] = await conn.query(
        `SELECT p.latitude, p.longitude, d.reference_lat, d.reference_lng
           FROM pharmacies p JOIN districts d ON d.id = p.district_id
          WHERE p.id = ?`, [pharmacy_id]);
      if (!ph.length) throw Object.assign(new Error("pharmacy_not_found"), { status: 404 });
      let eta = 45;
      if (ph[0].latitude != null && ph[0].reference_lat != null) {
        const rad = (x) => x * Math.PI / 180;
        const dLat = rad(ph[0].reference_lat - ph[0].latitude);
        const dLng = rad(ph[0].reference_lng - ph[0].longitude);
        const a = Math.sin(dLat / 2) ** 2 +
          Math.cos(rad(ph[0].latitude)) * Math.cos(rad(ph[0].reference_lat)) *
          Math.sin(dLng / 2) ** 2;
        const km = 6371 * 2 * Math.asin(Math.min(1, Math.sqrt(a)));
        eta = Math.min(90, 20 + Math.ceil(km * 4));
      }
      let total = 0;
      const priced = [];
      for (const line of lines) {
        const [inv] = await conn.query(
          `SELECT price, stock_quantity FROM pharmacy_inventory
            WHERE pharmacy_id = ? AND medicine_id = ? FOR UPDATE`,
          [pharmacy_id, line.medicine_id]);
        if (!inv.length) throw Object.assign(new Error("not_in_stock"), { status: 404 });
        if (inv[0].stock_quantity < line.quantity)
          throw Object.assign(new Error("insufficient_stock"), { status: 409 });
        total += Number(inv[0].price) * line.quantity;
        priced.push({ ...line, unit_price: inv[0].price });
      }
      total = Math.round(total * 100) / 100;
      const [ord] = await conn.query(
        `INSERT INTO orders
           (client_id, pharmacy_id, status, delivery_address, phone, total,
            payment_method, payment_status, card_id,
            estimated_delivery_minutes, expected_delivery_at)
         VALUES (?, ?, 'pending', ?, ?, ?, ?, ?, ?,
                 ?, DATE_ADD(NOW(), INTERVAL ? MINUTE))`,
        [req.client.client_id, pharmacy_id, delivery_address, phone, total,
         payment_method, payment_method === "card" ? "paid" : "pending",
         payment_method === "card" ? card_id : null, eta, eta]);
      for (const line of priced) {
        await conn.query(
          `INSERT INTO order_items (order_id, medicine_id, quantity, unit_price)
           VALUES (?, ?, ?, ?)`,
          [ord.insertId, line.medicine_id, line.quantity, line.unit_price]);
        await conn.query(
          `UPDATE pharmacy_inventory SET stock_quantity = stock_quantity - ?
            WHERE pharmacy_id = ? AND medicine_id = ?`,
          [line.quantity, pharmacy_id, line.medicine_id]);
      }
      grandTotal += total;
      created.push({ order_id: ord.insertId, pharmacy_id, total,
                     estimated_delivery_minutes: eta });
    }
    await conn.commit();
    res.status(201).json({ orders: created,
      order_id: created[0].order_id,
      total: Math.round(grandTotal * 100) / 100,
      message: "Order placed. The pharmacy will confirm it." });
  } catch (e) {
    await conn.rollback();
    res.status(e.status || 500).json({ error: e.status ? e.message : "order_failed" });
  } finally {
    conn.release();
  }
});

app.get("/api/client/orders", currentClient, async (req, res) => {
  const [rows] = await db.query(
    `SELECT o.id order_id, o.status, o.total, o.delivery_address, o.phone,
            o.payment_method, o.payment_status,
            o.estimated_delivery_minutes, o.expected_delivery_at,
            o.created_at, p.name pharmacy, m.name medicine,
            i.quantity, i.unit_price
       FROM orders o
       JOIN pharmacies p ON p.id = o.pharmacy_id
       JOIN order_items i ON i.order_id = o.id
       JOIN medicines m ON m.medicine_id = i.medicine_id
      WHERE o.client_id = ?
      ORDER BY o.created_at DESC, o.id DESC`,
    [req.client.client_id]);
  res.json(rows);
});

// Client cancels a pending order: stock goes back to the pharmacy.
app.post("/api/client/orders/:id/cancel", currentClient, async (req, res) => {
  const order_id = Number(req.params.id);
  if (!Number.isInteger(order_id)) return res.status(400).json({ error: "bad_id" });
  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();
    const [rows] = await conn.query(
      "SELECT pharmacy_id, status FROM orders WHERE id = ? AND client_id = ? FOR UPDATE",
      [order_id, req.client.client_id]);
    if (!rows.length) throw Object.assign(new Error("not_found"), { status: 404 });
    if (rows[0].status !== "pending")
      throw Object.assign(new Error("cannot_cancel"), { status: 409 });
    const [items] = await conn.query(
      "SELECT medicine_id, quantity FROM order_items WHERE order_id = ?", [order_id]);
    for (const it of items) {
      await conn.query(
        `UPDATE pharmacy_inventory SET stock_quantity = stock_quantity + ?
          WHERE pharmacy_id = ? AND medicine_id = ?`,
        [it.quantity, rows[0].pharmacy_id, it.medicine_id]);
    }
    await conn.query("UPDATE orders SET status = 'cancelled' WHERE id = ?", [order_id]);
    await conn.commit();
    res.json({ ok: true });
  } catch (e) {
    await conn.rollback();
    res.status(e.status || 500).json({ error: e.status ? e.message : "cancel_failed" });
  } finally {
    conn.release();
  }
});

// Pharmacy sees its incoming orders and updates their status.
app.get("/api/pharmacy/orders", currentPharmacy, async (req, res) => {
  const [rows] = await db.query(
    `SELECT o.id order_id, o.status, o.total, o.delivery_address, o.phone,
            o.payment_method, o.payment_status,
            o.estimated_delivery_minutes, o.expected_delivery_at,
            o.created_at, c.name client_name, m.name medicine,
            i.quantity, i.unit_price
       FROM orders o
       JOIN clients c ON c.id = o.client_id
       JOIN order_items i ON i.order_id = o.id
       JOIN medicines m ON m.medicine_id = i.medicine_id
      WHERE o.pharmacy_id = ?
      ORDER BY o.created_at DESC, o.id DESC`,
    [req.pharmacy.pharmacy_id]);
  res.json(rows);
});

app.put("/api/pharmacy/orders/:id/status", currentPharmacy, async (req, res) => {
  const order_id = Number(req.params.id);
  const status = String((req.body || {}).status || "");
  if (!Number.isInteger(order_id)) return res.status(400).json({ error: "bad_id" });
  if (!["confirmed", "delivered", "cancelled"].includes(status))
    return res.status(400).json({ error: "bad_status" });
  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();
    const [rows] = await conn.query(
      "SELECT status FROM orders WHERE id = ? AND pharmacy_id = ? FOR UPDATE",
      [order_id, req.pharmacy.pharmacy_id]);
    if (!rows.length) throw Object.assign(new Error("not_found"), { status: 404 });
    if (rows[0].status === "cancelled" || rows[0].status === "delivered")
      throw Object.assign(new Error("order_closed"), { status: 409 });
    if (status === "cancelled") {
      const [items] = await conn.query(
        "SELECT medicine_id, quantity FROM order_items WHERE order_id = ?", [order_id]);
      for (const it of items) {
        await conn.query(
          `UPDATE pharmacy_inventory SET stock_quantity = stock_quantity + ?
            WHERE pharmacy_id = ? AND medicine_id = ?`,
          [it.quantity, req.pharmacy.pharmacy_id, it.medicine_id]);
      }
    }
    await conn.query(
      `UPDATE orders SET status = ?,
         payment_status = IF(? = 'delivered', 'paid', payment_status)
        WHERE id = ?`, [status, status, order_id]);
    await conn.commit();
    res.json({ ok: true });
  } catch (e) {
    await conn.rollback();
    res.status(e.status || 500).json({ error: e.status ? e.message : "update_failed" });
  } finally {
    conn.release();
  }
});


const PORT = process.env.PORT || 3000;
// Unhandled error -> clean JSON so the UI shows a real message instead of a
// blank 500 page (e.g. MySQL stopped). Must come after all routes.
app.use((err, _req, res, _next) => {
  res.status(500).json({ error: "db_unavailable",
    detail: (err && (err.code || err.message)) || "unknown" });
});
app.listen(PORT, () => console.log(`Dawaya Pharmacy app on http://localhost:${PORT}`));
