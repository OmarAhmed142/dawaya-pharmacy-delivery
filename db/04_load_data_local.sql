-- Fast import of the medicine dataset (248218 records, ~3.1M rows total).
-- Run with the working directory = the db/ folder (so the 04_data/*.tsv
-- paths resolve), or edit the INFILE paths to absolute ones.
-- Workbench: allow LOAD DATA LOCAL first (one-time, as root/admin):
--   SET GLOBAL local_infile=ON;
USE delivery_pharmacy;
SET unique_checks=0; SET foreign_key_checks=0; SET autocommit=0;
START TRANSACTION;
LOAD DATA LOCAL INFILE '04_data/medicines.tsv' INTO TABLE medicines
  FIELDS TERMINATED BY '\t' LINES TERMINATED BY '\n'
  (medicine_id, name, chemical_class, habit_forming, therapeutic_class, action_class);
LOAD DATA LOCAL INFILE '04_data/side_effects.tsv' INTO TABLE medicine_side_effects
  FIELDS TERMINATED BY '\t' LINES TERMINATED BY '\n'
  (medicine_id, side_effect);
LOAD DATA LOCAL INFILE '04_data/substitutes.tsv' INTO TABLE medicine_substitutes
  FIELDS TERMINATED BY '\t' LINES TERMINATED BY '\n'
  (medicine_id, position, substitute_name);
LOAD DATA LOCAL INFILE '04_data/uses.tsv' INTO TABLE medicine_uses
  FIELDS TERMINATED BY '\t' LINES TERMINATED BY '\n'
  (medicine_id, position, use_description);
COMMIT;
SET unique_checks=1; SET foreign_key_checks=1; SET autocommit=1;
-- Empty fields (the literal 'NA' from the CSV) are encoded as \N -> NULL.
