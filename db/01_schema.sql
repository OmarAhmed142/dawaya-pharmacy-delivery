-- =====================================================================
-- DELIVERY PHARMACY MANAGEMENT SYSTEM — Core Schema (Stage 2)
-- MySQL 8.0+ / InnoDB / utf8mb4
--
-- Run in this order:
--   01_schema.sql            (this file — DDL only)
--   02_seed_regions.sql      (sample governorates/districts)
--   03_seed_pharmacies.sql   (sample pharmacies + demo accounts)
--   04_load_data_local.sql   (fast import of the 248k medicine dataset)
--   04_verify.sql            (record-count verification vs source CSV)
-- =====================================================================

CREATE DATABASE IF NOT EXISTS delivery_pharmacy
  CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE delivery_pharmacy;

SET FOREIGN_KEY_CHECKS = 0;
DROP TABLE IF EXISTS client_cards;
DROP TABLE IF EXISTS order_items;
DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS client_sessions;
DROP TABLE IF EXISTS clients;
DROP TABLE IF EXISTS pharmacy_inventory;
DROP TABLE IF EXISTS pharmacy_accounts;
DROP TABLE IF EXISTS pharmacies;
DROP TABLE IF EXISTS districts;
DROP TABLE IF EXISTS governorates;
DROP TABLE IF EXISTS medicine_substitutes;
DROP TABLE IF EXISTS medicine_uses;
DROP TABLE IF EXISTS medicine_side_effects;
DROP TABLE IF EXISTS medicines;
SET FOREIGN_KEY_CHECKS = 1;

-- ---------------------------------------------------------------------
-- Central medicine catalogue (source: medicine_dataset.csv, 248,218
-- records). Original CSV ids are preserved as the primary key. Fields
-- that do NOT exist in the source CSV are nullable and commented
-- "NOT IN SOURCE CSV" so no medical information is invented.
-- ---------------------------------------------------------------------
CREATE TABLE medicines (
  medicine_id         INT UNSIGNED NOT NULL COMMENT "source CSV 'id'",
  name                VARCHAR(160) NOT NULL COMMENT "max observed 107 chars + headroom",
  generic_name        VARCHAR(200) NULL COMMENT 'NOT IN SOURCE CSV — optional, currently NULL',
  description         TEXT NULL COMMENT 'NOT IN SOURCE CSV — optional, currently NULL',
  image_url           VARCHAR(500) NULL COMMENT 'NOT IN SOURCE CSV — optional, currently NULL',
  dosage_form         VARCHAR(200) NULL COMMENT 'NOT IN SOURCE CSV — optional. If filled later it is user-supplied, not a medical fact',
  dosage_instructions TEXT NULL COMMENT 'NOT IN SOURCE CSV — optional. Do not present as medical fact',
  chemical_class      VARCHAR(120) NULL COMMENT "max observed 69; 5 values contain embedded newlines, normalized to spaces",
  habit_forming       ENUM('Yes','No') NOT NULL DEFAULT 'No',
  therapeutic_class   VARCHAR(50)  NULL,
  action_class        VARCHAR(100) NULL,
  PRIMARY KEY (medicine_id),
  KEY idx_medicine_name (name),
  KEY idx_medicine_therapeutic (therapeutic_class)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Normalized one-to-many: the 42 flat sideEffect0..41 columns become
-- rows; (medicine_id, side_effect) is the PK so repeated text for one
-- medicine is stored once.
CREATE TABLE medicine_side_effects (
  medicine_id INT UNSIGNED NOT NULL,
  side_effect VARCHAR(100) NOT NULL,
  PRIMARY KEY (medicine_id, side_effect),
  KEY idx_side_effect (side_effect),
  CONSTRAINT fk_mse_medicine FOREIGN KEY (medicine_id)
    REFERENCES medicines(medicine_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Normalized one-to-many: use0..use4. Position kept because slot order
-- is part of the source data and a medicine may repeat a use text.
CREATE TABLE medicine_uses (
  medicine_id     INT UNSIGNED NOT NULL,
  position        TINYINT UNSIGNED NOT NULL,
  use_description VARCHAR(600) NOT NULL COMMENT "max observed 596; 4 values had embedded newlines, normalized to spaces",
  PRIMARY KEY (medicine_id, position),
  CONSTRAINT fk_mus_medicine FOREIGN KEY (medicine_id)
    REFERENCES medicines(medicine_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Normalized one-to-many: substitute0..substitute4 (brand names of
-- comparable products, straight from the CSV).
CREATE TABLE medicine_substitutes (
  medicine_id     INT UNSIGNED NOT NULL,
  position        TINYINT UNSIGNED NOT NULL,
  substitute_name VARCHAR(120) NOT NULL,
  PRIMARY KEY (medicine_id, position),
  KEY idx_substitute_name (substitute_name),
  CONSTRAINT fk_msu_medicine FOREIGN KEY (medicine_id)
    REFERENCES medicines(medicine_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- ---------------------------------------------------------------------
-- Location hierarchy (sample data — see 02_seed_regions.sql; the
-- medicine dataset contains no locations)
-- ---------------------------------------------------------------------
CREATE TABLE governorates (
  id        INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  name      VARCHAR(100) NOT NULL UNIQUE,
  is_sample TINYINT(1) NOT NULL DEFAULT 0 COMMENT '1 = demo/sample value, not part of the medicine dataset'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE districts (
  id             INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  governorate_id INT UNSIGNED NOT NULL,
  name           VARCHAR(120) NOT NULL,
  reference_lat  DECIMAL(10,7) NULL COMMENT 'sample reference point ONLY (no source data) — used for the documented distance fallback',
  reference_lng  DECIMAL(10,7) NULL COMMENT 'sample reference point ONLY (no source data)',
  UNIQUE KEY uq_district (governorate_id, name),
  KEY idx_district_gov (governorate_id),
  CONSTRAINT fk_dist_gov FOREIGN KEY (governorate_id)
    REFERENCES governorates(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- ---------------------------------------------------------------------
-- Pharmacies, accounts and per-pharmacy inventory.
-- Medicine facts live only in medicines; pharmacy-specific facts
-- (price, stock) in pharmacy_inventory. No duplicate medicine rows.
-- ---------------------------------------------------------------------
CREATE TABLE pharmacies (
  id             INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  name           VARCHAR(200) NOT NULL UNIQUE,
  phone          VARCHAR(40)  NOT NULL,
  address        VARCHAR(300) NOT NULL,
  governorate_id INT UNSIGNED NOT NULL,
  district_id    INT UNSIGNED NOT NULL,
  latitude       DECIMAL(10,7) NULL COMMENT 'NULL = unknown; search falls back to no-distance mode',
  longitude      DECIMAL(10,7) NULL COMMENT 'NULL = unknown; search falls back to no-distance mode',
  is_sample      TINYINT(1) NOT NULL DEFAULT 0,
  created_at     TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  KEY idx_pharmacy_location (governorate_id, district_id),
  CONSTRAINT fk_pharm_gov FOREIGN KEY (governorate_id)
    REFERENCES governorates(id) ON DELETE CASCADE,
  CONSTRAINT fk_pharm_dist FOREIGN KEY (district_id)
    REFERENCES districts(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE pharmacy_accounts (
  id            INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  pharmacy_id   INT UNSIGNED NOT NULL UNIQUE,
  email         VARCHAR(200) NOT NULL UNIQUE,
  password_hash VARCHAR(255) NOT NULL COMMENT 'scrypt: scrypt$N$r$p$saltB64$hashB64',
  created_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_acc_pharmacy FOREIGN KEY (pharmacy_id)
    REFERENCES pharmacies(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- One pharmacy's listing of a central medicine: price + stock only.
-- Deleting a row removes it from THAT pharmacy's inventory without
-- touching the central catalogue.
CREATE TABLE pharmacy_sessions (
  token_hash CHAR(64) PRIMARY KEY COMMENT 'SHA-256 of the session token (cookie stores the raw token)',
  account_id INT UNSIGNED NOT NULL,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  expires_at DATETIME NOT NULL,
  KEY idx_sess_account (account_id),
  CONSTRAINT fk_sess_account FOREIGN KEY (account_id)
    REFERENCES pharmacy_accounts(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE pharmacy_inventory (
  pharmacy_id    INT UNSIGNED NOT NULL,
  medicine_id    INT UNSIGNED NOT NULL,
  price          DECIMAL(10,2) NOT NULL CHECK (price >= 0),
  stock_quantity INT UNSIGNED NOT NULL DEFAULT 0,
  last_updated   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (pharmacy_id, medicine_id),
  KEY idx_inv_medicine (medicine_id),
  CONSTRAINT fk_inv_pharmacy FOREIGN KEY (pharmacy_id)
    REFERENCES pharmacies(id) ON DELETE CASCADE,
  CONSTRAINT fk_inv_medicine FOREIGN KEY (medicine_id)
    REFERENCES medicines(medicine_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- ---------------------------------------------------------------------
-- Clients and orders.
-- A client orders a medicine from one pharmacy; order_items stores the
-- quantity and the price at order time. Stock is decremented when the
-- order is placed and restored if the order is cancelled.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS clients (
  id            INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  name          VARCHAR(200) NOT NULL,
  email         VARCHAR(200) NOT NULL UNIQUE,
  phone         VARCHAR(40)  NOT NULL,
  address       VARCHAR(300) NOT NULL,
  password_hash VARCHAR(255) NOT NULL COMMENT 'scrypt: scrypt$N$r$p$saltB64$hashB64',
  created_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS client_sessions (
  token_hash CHAR(64) PRIMARY KEY COMMENT 'SHA-256 of the session token',
  client_id  INT UNSIGNED NOT NULL,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  expires_at DATETIME NOT NULL,
  KEY idx_client_sess_account (client_id),
  CONSTRAINT fk_client_sess FOREIGN KEY (client_id)
    REFERENCES clients(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS orders (
  id               INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  client_id        INT UNSIGNED NOT NULL,
  pharmacy_id      INT UNSIGNED NOT NULL,
  status           ENUM('pending','confirmed','delivered','cancelled')
                   NOT NULL DEFAULT 'pending',
  delivery_address VARCHAR(300) NOT NULL,
  phone            VARCHAR(40)  NOT NULL,
  total            DECIMAL(10,2) NOT NULL CHECK (total >= 0),
  payment_method   ENUM('cash','card') NOT NULL DEFAULT 'cash',
  payment_status   ENUM('pending','paid') NOT NULL DEFAULT 'pending',
  card_id          INT UNSIGNED NULL,
  estimated_delivery_minutes INT UNSIGNED NOT NULL DEFAULT 45,
  expected_delivery_at DATETIME NULL,
  created_at       TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  KEY idx_orders_client (client_id),
  KEY idx_orders_pharmacy (pharmacy_id),
  CONSTRAINT fk_orders_client FOREIGN KEY (client_id)
    REFERENCES clients(id) ON DELETE CASCADE,
  CONSTRAINT fk_orders_pharmacy FOREIGN KEY (pharmacy_id)
    REFERENCES pharmacies(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS order_items (
  order_id    INT UNSIGNED NOT NULL,
  medicine_id INT UNSIGNED NOT NULL,
  quantity    INT UNSIGNED NOT NULL CHECK (quantity > 0),
  unit_price  DECIMAL(10,2) NOT NULL CHECK (unit_price >= 0),
  PRIMARY KEY (order_id, medicine_id),
  CONSTRAINT fk_items_order FOREIGN KEY (order_id)
    REFERENCES orders(id) ON DELETE CASCADE,
  CONSTRAINT fk_items_medicine FOREIGN KEY (medicine_id)
    REFERENCES medicines(medicine_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Saved client cards: brand + last 4 digits ONLY, never the full number.
CREATE TABLE IF NOT EXISTS client_cards (
  id              INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  client_id       INT UNSIGNED NOT NULL,
  cardholder_name VARCHAR(200) NOT NULL,
  brand           VARCHAR(30)  NOT NULL,
  last4           CHAR(4)      NOT NULL,
  exp_month       TINYINT UNSIGNED NOT NULL,
  exp_year        SMALLINT UNSIGNED NOT NULL,
  created_at      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  KEY idx_cards_client (client_id),
  CONSTRAINT fk_cards_client FOREIGN KEY (client_id)
    REFERENCES clients(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
