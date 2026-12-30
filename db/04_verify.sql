-- Stage 4: verify the import against the source CSV.
-- Expected totals are embedded below (produced by build_imports.py).
USE delivery_pharmacy;

SELECT 'medicines' AS table_name, COUNT(*) AS db_count, 248218 AS expected,
       IF(COUNT(*) = 248218, 'OK', 'MISMATCH') AS status FROM medicines
UNION ALL
SELECT 'medicine_side_effects', COUNT(*), 1609763,
       IF(COUNT(*) = 1609763, 'OK', 'MISMATCH') FROM medicine_side_effects
UNION ALL
SELECT 'medicine_substitutes', COUNT(*), 1153539,
       IF(COUNT(*) = 1153539, 'OK', 'MISMATCH') FROM medicine_substitutes
UNION ALL
SELECT 'medicine_uses', COUNT(*), 362240,
       IF(COUNT(*) = 362240, 'OK', 'MISMATCH') FROM medicine_uses
UNION ALL
SELECT 'medicines_with_side_effects', COUNT(*), 248218,
       IF(COUNT(*) = 248218, 'OK', 'MISMATCH')
  FROM (SELECT medicine_id FROM medicine_side_effects GROUP BY medicine_id) t
UNION ALL
SELECT 'medicines_with_uses', COUNT(*), 248218,
       IF(COUNT(*) = 248218, 'OK', 'MISMATCH')
  FROM (SELECT medicine_id FROM medicine_uses GROUP BY medicine_id) t;

-- Spot checks against known source rows (ids 1 and 4):
SELECT medicine_id, name, chemical_class, habit_forming,
       therapeutic_class, action_class
FROM medicines WHERE medicine_id IN (1, 4);
-- 1: name 'augmentin 625 duo tablet', chemical_class NULL (was 'NA'),
--    habit 'No', therapeutic 'ANTI INFECTIVES', action NULL
-- 4: 'allegra 120mg tablet', 'Diphenylmethane Derivative', 'No',
--    'RESPIRATORY', 'H1 Antihistaminics (second Generation)'

-- 'NA' must have become NULL, not the string 'NA':
SELECT SUM(chemical_class IS NULL) AS null_chem,
       SUM(chemical_class = 'NA') AS bad_chem_strings
FROM medicines;
