-- =====================================================================
-- Client accounts + orders (additive migration).
-- Safe to run on the existing database: it only creates the new tables
-- if they do not exist and never touches existing data.
--   mysql -u root -p delivery_pharmacy < db/06_client_orders.sql
-- =====================================================================
USE delivery_pharmacy;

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
