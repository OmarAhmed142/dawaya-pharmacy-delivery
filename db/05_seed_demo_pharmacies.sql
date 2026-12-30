-- Fictional demo pharmacies (spec allows sample data, flagged is_sample = 1).
-- Two Egyptian chain names ("Misr", "El Ezaby") are placed in EVERY district,
-- and each is stocked with the FULL central medicine catalogue, so a guest
-- search for any medicine in any district is never empty.
-- 24 pharmacies: ids 101..124 (2 chains x 12 districts).
-- GPS is left NULL on purpose: these are demo branches, and a 0 km
-- "distance" from the district reference point would fake precision.
-- Results show "distance unknown" (documented fallback), sorted last.
-- To remove:
--   DELETE FROM pharmacy_inventory WHERE pharmacy_id BETWEEN 101 AND 124;
--   DELETE FROM pharmacies WHERE id BETWEEN 101 AND 124;
USE delivery_pharmacy;
SET AUTOCOMMIT = 0;

INSERT INTO pharmacies
  (id, name, phone, address, governorate_id, district_id, is_sample)
SELECT 100 + (d.id - 1) * 2 + c.i,
       CONCAT(c.chain, ' - ', g.name, ' ', d.name),
       CONCAT('010', LPAD(c.i, 2, '0'), '1', LPAD(d.id, 2, '0')),
       CONCAT(c.chain, ' main branch, ', g.name, ' ', d.name),
       d.governorate_id, d.id,
       1
FROM (SELECT 1 i, 'Misr Pharmacy' chain UNION ALL SELECT 2, 'El Ezaby Pharmacy') c
JOIN districts d ON TRUE
JOIN governorates g ON g.id = d.governorate_id
ORDER BY d.id, c.i;

-- Every pharmacy in 101..124 lists the whole catalogue, all in stock.
SET FOREIGN_KEY_CHECKS = 0; -- bulk load; ids are guaranteed valid by the FKs above
INSERT INTO pharmacy_inventory (pharmacy_id, medicine_id, price, stock_quantity)
SELECT p.id, m.medicine_id,
       ROUND(15 + (m.medicine_id % 150) + (p.id % 40), 2),
       50 + (m.medicine_id % 100)
FROM pharmacies p
CROSS JOIN medicines m
WHERE p.id BETWEEN 101 AND 124;
SET FOREIGN_KEY_CHECKS = 1;

COMMIT;
