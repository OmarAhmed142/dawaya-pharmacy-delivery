-- Sample pharmacy data (spec §8.4: sample pharmacies allowed; medicines
-- are NOT — they come from the real CSV import in 04_load_data_local.sql).
-- Demo logins are intentionally weak and marked for change:
--   demo@pharm.com  /  Demo1234!
--   pharma@pharm.com / Pharma123!
USE delivery_pharmacy;

INSERT INTO pharmacies
  (id, name, phone, address, governorate_id, district_id, latitude, longitude, is_sample)
VALUES
  (1, 'City Care Pharmacy',      '0100000001', '12 Tahrir Sq, Downtown',        1, 1, 30.0444, 31.2357, 1),
  (2, 'Green Cross Pharmacy',    '0100000002', '45 26th St, Nasr City',        1, 2, 30.0500, 31.3500, 1),
  (3, 'Maadi Health Pharmacy',   '0100000003', '9 University St, Maadi',       1, 3, 30.0100, 31.2200, 1),
  (4, 'Giza Square Pharmacy',    '0100000004', '3 Pyramids Rd, Dokki',         2, 4, 30.0150, 31.2050, 1),
  (5, 'Alex Central Pharmacy',   '0100000005', '70 Corniche El Nil, Smouha',  3, 7, 31.1850, 30.5830, 1),
  (6, 'Damietta Point Pharmacy', '0100000006', '5 El-Gumra St, El-Gumra',     4, 10, 31.0600, 31.7900, 1);

INSERT INTO pharmacy_accounts (pharmacy_id, email, password_hash) VALUES
  (1, 'demo@pharm.com',   'scrypt$16384$8$1$Thokpz6ttMDIFjJ7PwjSaA==$JaEq3f9s9yJqFQhjXGSwIqetRgrcSLdLipix0435gGKu5f6HczrIFFnoqqfBQGsnLh0299U6Ke4bbuBrKPawCw=='),
  (2, 'pharma@pharm.com', 'scrypt$16384$8$1$1dtVRjm1QduxZRIyp32PNA==$DYqiEO84vvqkECL+moWbWq0zhXuSjHCNISayKY+hI+ZV7f1P7lXX4itCldUqRa3WRVynBTPTdUL6k7YhNj7Zww==');
-- Both demo passwords: "Demo1234!" (City Care) and "Pharma123!" (Green Cross).
-- Hash format: scrypt$N$r$p$saltB64$hashB64 — verified by app/server.js verifyPassword().

-- Demo stock: real medicine ids from the CSV. City Care keeps medicine 1 in
-- stock, out of stock, and lists a second medicine; Green Cross lists one.
INSERT INTO pharmacy_inventory (pharmacy_id, medicine_id, price, stock_quantity) VALUES
  (1, 1, 45.50, 120),   -- augmentin 625 duo tablet  (in stock)
  (1, 2, 38.00, 0),     -- azithral 500 tablet        (deliberately out of stock)
  (1, 3, 60.00, 45),
  (2, 1, 47.00, 30),
  (2, 4, 55.25, 8);
