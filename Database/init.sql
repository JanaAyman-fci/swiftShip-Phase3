-- =============================================================
-- SwiftShip – Database initialisation script
-- Assembled from migrations 001-005 + seed data
-- Runs automatically on first container start via
-- /docker-entrypoint-initdb.d/
-- =============================================================

CREATE DATABASE IF NOT EXISTS swiftship;
USE swiftship;

-- ── 001: users ───────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS users (
    id            BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    name          VARCHAR(100)  NOT NULL,
    email         VARCHAR(255)  NOT NULL UNIQUE,
    phone         VARCHAR(20)   NOT NULL,
    password_hash VARCHAR(255)  NOT NULL,
    role          ENUM('customer','courier','admin') NOT NULL DEFAULT 'customer',
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- ── 002 + 004: shipments ─────────────────────────────────────
CREATE TABLE IF NOT EXISTS shipments (
    id                  BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    tracking_number     VARCHAR(30)   NOT NULL UNIQUE,
    user_id             BIGINT UNSIGNED NOT NULL,
    courier_id          BIGINT UNSIGNED NULL,
    sender_name         VARCHAR(100)  NOT NULL,
    sender_phone        VARCHAR(20)   NOT NULL,
    pickup_address      TEXT          NULL,
    receiver_name       VARCHAR(100)  NOT NULL,
    receiver_phone      VARCHAR(20)   NOT NULL,
    receiver_address    TEXT          NOT NULL,
    delivery_time       DATETIME      NULL,
    package_description VARCHAR(255)  NOT NULL,
    delivery_fee        DECIMAL(10,2) NOT NULL DEFAULT 0.00,
    status              ENUM('pending','assigned','accepted','picked_up','in_transit','delivered','cancelled')
                        NOT NULL DEFAULT 'pending',
    created_at          TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,

    FOREIGN KEY (user_id)    REFERENCES users(id),
    FOREIGN KEY (courier_id) REFERENCES users(id) ON DELETE SET NULL,

    INDEX idx_shipments_user_id       (user_id),
    INDEX idx_shipments_courier_id    (courier_id),
    INDEX idx_shipments_tracking_number (tracking_number),
    INDEX idx_shipments_status        (status)
);

-- ── 003 + 005: shipment_history ───────────────────────────────
CREATE TABLE IF NOT EXISTS shipment_history (
    id          BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    shipment_id BIGINT UNSIGNED NOT NULL,
    old_status  VARCHAR(30),
    new_status  VARCHAR(30) NOT NULL,
    notes       TEXT,
    changed_by  BIGINT UNSIGNED NULL,
    changed_at  TIMESTAMP DEFAULT CURRENT_TIMESTAMP,

    FOREIGN KEY (shipment_id) REFERENCES shipments(id) ON DELETE CASCADE,
    FOREIGN KEY (changed_by)  REFERENCES users(id)     ON DELETE SET NULL,

    INDEX idx_history_shipment_id (shipment_id)
);

-- ── Seed Users (all passwords = SwiftShip#2026) ───────────────
INSERT INTO users (name,email,phone,password_hash,role) VALUES
  ('Admin User',    'admin@swiftship.test',    '01000000001','$2a$10$iQOF91Co/yUwHcj1pYmsCeVHVc4d993OKT6ckvXXzCOdnp91tv9lO','admin'),
  ('Courier One',   'courier1@swiftship.test', '01000000002','$2a$10$iQOF91Co/yUwHcj1pYmsCeVHVc4d993OKT6ckvXXzCOdnp91tv9lO','courier'),
  ('Courier Two',   'courier2@swiftship.test', '01000000003','$2a$10$iQOF91Co/yUwHcj1pYmsCeVHVc4d993OKT6ckvXXzCOdnp91tv9lO','courier'),
  ('Customer One',  'customer1@swiftship.test','01000000004','$2a$10$iQOF91Co/yUwHcj1pYmsCeVHVc4d993OKT6ckvXXzCOdnp91tv9lO','customer'),
  ('Customer Two',  'customer2@swiftship.test','01000000005','$2a$10$iQOF91Co/yUwHcj1pYmsCeVHVc4d993OKT6ckvXXzCOdnp91tv9lO','customer')
ON DUPLICATE KEY UPDATE
  name=VALUES(name), phone=VALUES(phone),
  password_hash=VALUES(password_hash), role=VALUES(role);

-- ── Seed Sample Shipments & History ───────────────────────────
INSERT INTO shipments (tracking_number,user_id,courier_id,sender_name,sender_phone,pickup_address,receiver_name,receiver_phone,receiver_address,delivery_time,package_description,delivery_fee,status) 
VALUES ('SWIFT-DEV-001',(SELECT id FROM users WHERE email='customer1@swiftship.test'),NULL,'Test Sender','01000000004','Cairo warehouse','Test Receiver','01000000005','Giza address','2026-12-01 13:00:00','Sample package 1',26,'pending') 
ON DUPLICATE KEY UPDATE tracking_number=VALUES(tracking_number);

INSERT INTO shipment_history(shipment_id,old_status,new_status,notes,changed_by) 
SELECT s.id,NULL,'pending','Seed fixture',u.id 
FROM shipments s JOIN users u ON u.email='admin@swiftship.test' 
WHERE s.tracking_number='SWIFT-DEV-001' AND NOT EXISTS(SELECT 1 FROM shipment_history h WHERE h.shipment_id=s.id);

INSERT INTO shipments (tracking_number,user_id,courier_id,sender_name,sender_phone,pickup_address,receiver_name,receiver_phone,receiver_address,delivery_time,package_description,delivery_fee,status) 
VALUES ('SWIFT-DEV-002',(SELECT id FROM users WHERE email='customer2@swiftship.test'),(SELECT id FROM users WHERE email='courier1@swiftship.test'),'Test Sender','01000000004','Cairo warehouse','Test Receiver','01000000005','Giza address','2026-12-01 13:00:00','Sample package 2',27,'assigned') 
ON DUPLICATE KEY UPDATE tracking_number=VALUES(tracking_number);

INSERT INTO shipment_history(shipment_id,old_status,new_status,notes,changed_by) 
SELECT s.id,NULL,'assigned','Seed fixture',u.id 
FROM shipments s JOIN users u ON u.email='admin@swiftship.test' 
WHERE s.tracking_number='SWIFT-DEV-002' AND NOT EXISTS(SELECT 1 FROM shipment_history h WHERE h.shipment_id=s.id);

INSERT INTO shipments (tracking_number,user_id,courier_id,sender_name,sender_phone,pickup_address,receiver_name,receiver_phone,receiver_address,delivery_time,package_description,delivery_fee,status) 
VALUES ('SWIFT-DEV-003',(SELECT id FROM users WHERE email='customer1@swiftship.test'),(SELECT id FROM users WHERE email='courier2@swiftship.test'),'Test Sender','01000000004','Cairo warehouse','Test Receiver','01000000005','Giza address','2026-12-01 13:00:00','Sample package 3',28,'accepted') 
ON DUPLICATE KEY UPDATE tracking_number=VALUES(tracking_number);

INSERT INTO shipment_history(shipment_id,old_status,new_status,notes,changed_by) 
SELECT s.id,NULL,'accepted','Seed fixture',u.id 
FROM shipments s JOIN users u ON u.email='admin@swiftship.test' 
WHERE s.tracking_number='SWIFT-DEV-003' AND NOT EXISTS(SELECT 1 FROM shipment_history h WHERE h.shipment_id=s.id);

INSERT INTO shipments (tracking_number,user_id,courier_id,sender_name,sender_phone,pickup_address,receiver_name,receiver_phone,receiver_address,delivery_time,package_description,delivery_fee,status) 
VALUES ('SWIFT-DEV-004',(SELECT id FROM users WHERE email='customer2@swiftship.test'),(SELECT id FROM users WHERE email='courier1@swiftship.test'),'Test Sender','01000000004','Cairo warehouse','Test Receiver','01000000005','Giza address','2026-12-01 13:00:00','Sample package 4',29,'picked_up') 
ON DUPLICATE KEY UPDATE tracking_number=VALUES(tracking_number);

INSERT INTO shipment_history(shipment_id,old_status,new_status,notes,changed_by) 
SELECT s.id,NULL,'picked_up','Seed fixture',u.id 
FROM shipments s JOIN users u ON u.email='admin@swiftship.test' 
WHERE s.tracking_number='SWIFT-DEV-004' AND NOT EXISTS(SELECT 1 FROM shipment_history h WHERE h.shipment_id=s.id);

INSERT INTO shipments (tracking_number,user_id,courier_id,sender_name,sender_phone,pickup_address,receiver_name,receiver_phone,receiver_address,delivery_time,package_description,delivery_fee,status) 
VALUES ('SWIFT-DEV-005',(SELECT id FROM users WHERE email='customer1@swiftship.test'),(SELECT id FROM users WHERE email='courier2@swiftship.test'),'Test Sender','01000000004','Cairo warehouse','Test Receiver','01000000005','Giza address','2026-12-01 13:00:00','Sample package 5',30,'in_transit') 
ON DUPLICATE KEY UPDATE tracking_number=VALUES(tracking_number);

INSERT INTO shipment_history(shipment_id,old_status,new_status,notes,changed_by) 
SELECT s.id,NULL,'in_transit','Seed fixture',u.id 
FROM shipments s JOIN users u ON u.email='admin@swiftship.test' 
WHERE s.tracking_number='SWIFT-DEV-005' AND NOT EXISTS(SELECT 1 FROM shipment_history h WHERE h.shipment_id=s.id);

INSERT INTO shipments (tracking_number,user_id,courier_id,sender_name,sender_phone,pickup_address,receiver_name,receiver_phone,receiver_address,delivery_time,package_description,delivery_fee,status) 
VALUES ('SWIFT-DEV-006',(SELECT id FROM users WHERE email='customer2@swiftship.test'),(SELECT id FROM users WHERE email='courier1@swiftship.test'),'Test Sender','01000000004','Cairo warehouse','Test Receiver','01000000005','Giza address','2026-12-01 13:00:00','Sample package 6',31,'delivered') 
ON DUPLICATE KEY UPDATE tracking_number=VALUES(tracking_number);

INSERT INTO shipment_history(shipment_id,old_status,new_status,notes,changed_by) 
SELECT s.id,NULL,'delivered','Seed fixture',u.id 
FROM shipments s JOIN users u ON u.email='admin@swiftship.test' 
WHERE s.tracking_number='SWIFT-DEV-006' AND NOT EXISTS(SELECT 1 FROM shipment_history h WHERE h.shipment_id=s.id);

INSERT INTO shipments (tracking_number,user_id,courier_id,sender_name,sender_phone,pickup_address,receiver_name,receiver_phone,receiver_address,delivery_time,package_description,delivery_fee,status) 
VALUES ('SWIFT-DEV-007',(SELECT id FROM users WHERE email='customer1@swiftship.test'),NULL,'Test Sender','01000000004','Cairo warehouse','Test Receiver','01000000005','Giza address','2026-12-01 13:00:00','Sample package 7',32,'cancelled') 
ON DUPLICATE KEY UPDATE tracking_number=VALUES(tracking_number);

INSERT INTO shipment_history(shipment_id,old_status,new_status,notes,changed_by) 
SELECT s.id,NULL,'cancelled','Seed fixture',u.id 
FROM shipments s JOIN users u ON u.email='admin@swiftship.test' 
WHERE s.tracking_number='SWIFT-DEV-007' AND NOT EXISTS(SELECT 1 FROM shipment_history h WHERE h.shipment_id=s.id);

INSERT INTO shipments (tracking_number,user_id,courier_id,sender_name,sender_phone,pickup_address,receiver_name,receiver_phone,receiver_address,delivery_time,package_description,delivery_fee,status) 
VALUES ('SWIFT-DEV-008',(SELECT id FROM users WHERE email='customer2@swiftship.test'),NULL,'Test Sender','01000000004','Cairo warehouse','Test Receiver','01000000005','Giza address','2026-12-01 13:00:00','Sample package 8',33,'pending') 
ON DUPLICATE KEY UPDATE tracking_number=VALUES(tracking_number);

INSERT INTO shipment_history(shipment_id,old_status,new_status,notes,changed_by) 
SELECT s.id,NULL,'pending','Seed fixture',u.id 
FROM shipments s JOIN users u ON u.email='admin@swiftship.test' 
WHERE s.tracking_number='SWIFT-DEV-008' AND NOT EXISTS(SELECT 1 FROM shipment_history h WHERE h.shipment_id=s.id);
