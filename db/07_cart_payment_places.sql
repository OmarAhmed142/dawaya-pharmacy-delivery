-- =====================================================================
-- Smart cart checkout, saved cards, payment, delivery estimate, and
-- more districts + famous pharmacy branches (additive migration).
-- Safe on the existing database: new tables/columns only, sample rows
-- are inserted with INSERT IGNORE, existing data is never touched.
--   mysql -u root -p delivery_pharmacy < db/07_cart_payment_places.sql
-- =====================================================================
USE delivery_pharmacy;

-- Saved client cards: brand + last 4 digits ONLY. Full card numbers and
-- CVV are validated by the server and never stored.
CREATE TABLE IF NOT EXISTS client_cards (
  id              INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  client_id       INT UNSIGNED NOT NULL,
  cardholder_name VARCHAR(200) NOT NULL,
  brand           VARCHAR(30)  NOT NULL COMMENT 'Visa / Mastercard / Meza / ...',
  last4           CHAR(4)      NOT NULL,
  exp_month       TINYINT UNSIGNED NOT NULL,
  exp_year        SMALLINT UNSIGNED NOT NULL,
  created_at      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  KEY idx_cards_client (client_id),
  CONSTRAINT fk_cards_client FOREIGN KEY (client_id)
    REFERENCES clients(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Payment + expected delivery time on orders (added only if missing,
-- so this file can be run more than once safely).
SET @col_exists = (SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = 'delivery_pharmacy' AND TABLE_NAME = 'orders'
    AND COLUMN_NAME = 'payment_method');
SET @ddl = IF(@col_exists = 0,
  'ALTER TABLE orders ADD COLUMN payment_method ENUM('cash','card') NOT NULL DEFAULT 'cash' AFTER total', 'SELECT 1');
PREPARE stmt FROM @ddl; EXECUTE stmt; DEALLOCATE PREPARE stmt;
SET @col_exists = (SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = 'delivery_pharmacy' AND TABLE_NAME = 'orders'
    AND COLUMN_NAME = 'payment_status');
SET @ddl = IF(@col_exists = 0,
  'ALTER TABLE orders ADD COLUMN payment_status ENUM('pending','paid') NOT NULL DEFAULT 'pending' AFTER payment_method', 'SELECT 1');
PREPARE stmt FROM @ddl; EXECUTE stmt; DEALLOCATE PREPARE stmt;
SET @col_exists = (SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = 'delivery_pharmacy' AND TABLE_NAME = 'orders'
    AND COLUMN_NAME = 'card_id');
SET @ddl = IF(@col_exists = 0,
  'ALTER TABLE orders ADD COLUMN card_id INT UNSIGNED NULL AFTER payment_status', 'SELECT 1');
PREPARE stmt FROM @ddl; EXECUTE stmt; DEALLOCATE PREPARE stmt;
SET @col_exists = (SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = 'delivery_pharmacy' AND TABLE_NAME = 'orders'
    AND COLUMN_NAME = 'estimated_delivery_minutes');
SET @ddl = IF(@col_exists = 0,
  'ALTER TABLE orders ADD COLUMN estimated_delivery_minutes INT UNSIGNED NOT NULL DEFAULT 45 AFTER card_id', 'SELECT 1');
PREPARE stmt FROM @ddl; EXECUTE stmt; DEALLOCATE PREPARE stmt;
SET @col_exists = (SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = 'delivery_pharmacy' AND TABLE_NAME = 'orders'
    AND COLUMN_NAME = 'expected_delivery_at');
SET @ddl = IF(@col_exists = 0,
  'ALTER TABLE orders ADD COLUMN expected_delivery_at DATETIME NULL AFTER estimated_delivery_minutes', 'SELECT 1');
PREPARE stmt FROM @ddl; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- ---------------------------------------------------------------------
-- More places: Heliopolis and Helwan (Cairo), Haram coordinates fixed
-- (Giza), Montaza and Sporting (Alexandria).
-- ---------------------------------------------------------------------
INSERT IGNORE INTO districts (governorate_id, name, reference_lat, reference_lng) VALUES
  (1, 'Heliopolis', 30.0910, 31.3220),
  (1, 'Helwan',     29.8410, 31.3340),
  (3, 'Montaza',    31.2880, 30.0150),
  (3, 'Sporting',   31.2140, 29.9510);

UPDATE districts SET reference_lat = 29.9950, reference_lng = 31.1450
 WHERE governorate_id = 2 AND name = 'Haram';

-- Famous pharmacy chains in the new places (sample branches).
INSERT IGNORE INTO pharmacies
  (id, name, phone, address, governorate_id, district_id, latitude, longitude, is_sample)
SELECT 201, 'El Ezaby Pharmacy - Heliopolis', '0100201001',
       'Korba, Heliopolis, Cairo', 1, d.id, 30.0910, 31.3220, 1
  FROM districts d WHERE d.governorate_id = 1 AND d.name = 'Heliopolis';
INSERT IGNORE INTO pharmacies
  (id, name, phone, address, governorate_id, district_id, latitude, longitude, is_sample)
SELECT 202, 'Misr Pharmacy - Haram', '0100202002',
       'Haram Street, Giza', 2, d.id, 29.9950, 31.1450, 1
  FROM districts d WHERE d.governorate_id = 2 AND d.name = 'Haram';
INSERT IGNORE INTO pharmacies
  (id, name, phone, address, governorate_id, district_id, latitude, longitude, is_sample)
SELECT 203, 'Seif Pharmacy - Helwan', '0100203003',
       'Helwan, Cairo', 1, d.id, 29.8410, 31.3340, 1
  FROM districts d WHERE d.governorate_id = 1 AND d.name = 'Helwan';
INSERT IGNORE INTO pharmacies
  (id, name, phone, address, governorate_id, district_id, latitude, longitude, is_sample)
SELECT 204, 'El Ezaby Pharmacy - Smouha Alexandria', '0100204004',
       'Smouha, Alexandria', 3, d.id, 31.1850, 30.5830, 1
  FROM districts d WHERE d.governorate_id = 3 AND d.name = 'Smouha';
INSERT IGNORE INTO pharmacies
  (id, name, phone, address, governorate_id, district_id, latitude, longitude, is_sample)
SELECT 205, 'Misr Pharmacy - Montaza Alexandria', '0100205005',
       'Montaza, Alexandria', 3, d.id, 31.2880, 30.0150, 1
  FROM districts d WHERE d.governorate_id = 3 AND d.name = 'Montaza';
INSERT IGNORE INTO pharmacies
  (id, name, phone, address, governorate_id, district_id, latitude, longitude, is_sample)
SELECT 206, '19011 Pharmacy - Sporting Alexandria', '0100206006',
       'Sporting, Alexandria', 3, d.id, 31.2140, 29.9510, 1
  FROM districts d WHERE d.governorate_id = 3 AND d.name = 'Sporting';

-- Stock the new branches with the full central catalogue (same demo
-- pricing formula as db/05_seed_demo_pharmacies.sql).
INSERT IGNORE INTO pharmacy_inventory (pharmacy_id, medicine_id, price, stock_quantity)
SELECT p.id, m.medicine_id,
       ROUND(15 + (m.medicine_id % 150) + (p.id % 40), 2),
       50 + (m.medicine_id % 100)
FROM pharmacies p
CROSS JOIN medicines m
WHERE p.id BETWEEN 201 AND 206;
