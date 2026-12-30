-- Sample location data (spec §8.4: sample data allowed for supporting
-- entities; medicines must come from the real CSV import).
USE delivery_pharmacy;

INSERT INTO governorates (id, name, is_sample) VALUES
  (1, 'Cairo',      1),
  (2, 'Giza',       1),
  (3, 'Alexandria', 1),
  (4, 'Damietta',   1);

INSERT INTO districts (governorate_id, name, reference_lat, reference_lng) VALUES
  (1, 'Downtown', 30.0444, 31.2357),
  (1, 'Nasr City', 30.0500, 31.3500),
  (1, 'Maadi',     30.0100, 31.2200),
  (2, 'Dokki',     30.0150, 31.2050),
  (2, 'Haram',     30.0500, 31.2300),
  (2, 'Zamalek',   30.0450, 31.2250),
  (3, 'New Alexandria', 31.1800, 30.5600),
  (3, 'Smouha',     31.1850, 30.5830),
  (3, 'Ramlesna',   31.2100, 30.5200),
  (4, 'Downtown',   31.0630, 31.8050),
  (4, 'Industrial Area', 31.0550, 31.8150),
  (4, 'El-Gumra',   31.0600, 31.7900);
-- reference_lat/lng are sample points (no source data). The search uses
-- them only when a customer searches by district and a pharmacy has no
-- coordinates: distance becomes "from the district reference point"
-- and the UI says so. See docs/README.md §Distance calculation.
