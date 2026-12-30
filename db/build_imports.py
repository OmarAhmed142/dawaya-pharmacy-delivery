#!/usr/bin/env python3
"""Stage 3: convert medicine_dataset.csv into MySQL import files.

Generates (paths relative to this db/ folder):
  04_data/medicines.tsv, side_effects.tsv, substitutes.tsv, uses.tsv
      -> fast path, loaded by 04_load_data_local.sql (LOAD DATA LOCAL)
  04_data/inserts/*.sql
      -> plain-INSERT fallback if LOAD DATA LOCAL is unavailable
  04_load_data_local.sql, 04_verify.sql (expected counts embedded)

Run:  python -I db\\build_imports.py     (from the project root, any Python 3)
"""
import csv
import os
import sys

BASE = os.path.dirname(os.path.abspath(__file__))
CSV_PATH = os.path.join(os.path.dirname(BASE), "medicine_dataset.csv")
OUT = os.path.join(BASE, "04_data")
INS = os.path.join(OUT, "inserts")

SE_COLS = [f"sideEffect{i}" for i in range(42)]
USE_COLS = [f"use{i}" for i in range(5)]
SUB_COLS = [f"substitute{i}" for i in range(5)]

CHUNK = {"medicines": 20000, "side_effects": 100000,
         "substitutes": 50000, "uses": 50000}  # rows per fallback .sql file
BATCH = 2000  # rows per INSERT statement


def clean(v):
    """Trim + collapse embedded whitespace.

    The source CSV contains 11 cells with embedded CR/LF/TAB characters
    (5 chemical-class values like '...derivative\\r\\n{Phenylhydrazines}',
    4 use0 texts with a blank line inside, 2 name values with an extra
    tab in 'cetrezol l\\t 5mg tablet'). Whitespace is normalized to a
    single space so values stay in one cell; no medical text is dropped.
    """
    return " ".join((v or "").split())


def check_safe(v, ctx):
    """After clean() these chars must be gone; TSV + SQL escaping rely on it."""
    if "\t" in v or "\n" in v or "\r" in v or "\\" in v:
        sys.exit(f"UNEXPECTED CHARACTER in {ctx}: {v!r}")


class TsvWriter:
    def __init__(self, path):
        self.f = open(path, "w", newline="", encoding="utf-8")

    def row(self, *cells):
        self.f.write("\t".join("\\N" if c == "" else c for c in cells) + "\n")

    def close(self):
        self.f.close()


class ChunkInsertWriter:
    """Writes INSERT statements split across numbered .sql files."""

    def __init__(self, table, cols, prefix, chunk, batch):
        self.table, self.cols, self.prefix = table, cols, prefix
        self.chunk, self.batch = chunk, batch
        self.colsql = "(" + ", ".join(cols) + ")"
        self.rows = self.infile_rows = 0
        self.buf, self.out, self.file = [], None, 0

    def _open_file(self):
        self.file += 1
        self.infile_rows = 0
        self.out = open(os.path.join(INS, "%s_%03d.sql" % (self.prefix, self.file)),
                        "w", encoding="utf-8")
        self.out.write("-- %s chunk %d (plain-INSERT fallback; LOAD DATA LOCAL preferred)\n"
                       % (self.table, self.file))
        self.out.write("USE delivery_pharmacy;\n")
        self.out.write("SET unique_checks=0; SET foreign_key_checks=0; SET autocommit=0;\n"
                       "START TRANSACTION;\n")

    def _flush_batch(self):
        if self.buf:
            self.out.write("INSERT INTO %s %s VALUES\n" % (self.table, self.colsql))
            self.out.write(",\n".join(self.buf))
            self.out.write(";\n")
            self.infile_rows += len(self.buf)
            self.buf = []

    def _end_file(self):
        self.out.write("COMMIT;\nSET unique_checks=1; SET foreign_key_checks=1; SET autocommit=1;\n")
        self.out.close()
        self.out = None

    def add(self, values):
        esc = lambda v: "NULL" if v == "" else "'" + v.replace("'", "''") + "'"
        if self.out is None:
            self._open_file()
        self.buf.append("(" + ",".join(esc(v) for v in values) + ")")
        self.rows += 1
        if len(self.buf) >= self.batch:
            self._flush_batch()
            if self.infile_rows >= self.chunk:
                self._end_file()
                self._open_file()

    def close(self):
        self._flush_batch()
        if self.out:
            self._end_file()


def main():
    if not os.path.exists(CSV_PATH):
        sys.exit(f"CSV not found at {CSV_PATH}")
    os.makedirs(INS, exist_ok=True)
    for f in os.listdir(INS):
        os.remove(os.path.join(INS, f))

    tsv_main = TsvWriter(os.path.join(OUT, "medicines.tsv"))
    tsv_se = TsvWriter(os.path.join(OUT, "side_effects.tsv"))
    tsv_sub = TsvWriter(os.path.join(OUT, "substitutes.tsv"))
    tsv_use = TsvWriter(os.path.join(OUT, "uses.tsv"))
    w_main = ChunkInsertWriter("medicines",
                               ["medicine_id", "name", "chemical_class", "habit_forming",
                                "therapeutic_class", "action_class"],
                               "medicines", CHUNK["medicines"], BATCH)
    w_se = ChunkInsertWriter("medicine_side_effects", ["medicine_id", "side_effect"],
                             "side_effects", CHUNK["side_effects"], BATCH)
    w_sub = ChunkInsertWriter("medicine_substitutes",
                              ["medicine_id", "position", "substitute_name"],
                              "substitutes", CHUNK["substitutes"], BATCH)
    w_use = ChunkInsertWriter("medicine_uses",
                              ["medicine_id", "position", "use_description"],
                              "uses", CHUNK["uses"], BATCH)

    seen_ids, habits, se_pairs = set(), set(), set()
    n_recs = n_sub = n_use = rows_with_se = rows_with_use = 0
    n_se_cells = 0  # raw non-empty sideEffect cells (before de-dup)

    with open(CSV_PATH, newline="", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        assert reader.fieldnames[0] == "id", "unexpected CSV header"
        for row in reader:
            mid = clean(row["id"])
            if not mid.isdigit() or mid in seen_ids:
                sys.exit(f"bad or duplicate id: {mid!r}")
            seen_ids.add(mid)
            name = clean(row["name"])
            if not name:
                sys.exit(f"record {mid} has empty name")
            check_safe(name, f"record {mid} name")
            chem = "" if clean(row["Chemical Class"]) == "NA" else clean(row["Chemical Class"])
            ther = "" if clean(row["Therapeutic Class"]) == "NA" else clean(row["Therapeutic Class"])
            act = "" if clean(row["Action Class"]) == "NA" else clean(row["Action Class"])
            habit = clean(row["Habit Forming"])
            if habit not in ("Yes", "No"):
                sys.exit(f"record {mid}: unexpected Habit Forming value {habit!r}")
            habits.add(habit)
            for v in (chem, ther, act):
                check_safe(v, f"record {mid} class")

            n_recs += 1
            tsv_main.row(mid, name, chem, habit, ther, act)
            w_main.add([mid, name, chem, habit, ther, act])

            if any(clean(row[c]) for c in SE_COLS):
                rows_with_se += 1
            for c in SE_COLS:
                v = clean(row[c])
                if v:
                    n_se_cells += 1
                    check_safe(v, f"record {mid} {c}")
                    key = (mid, v)
                    if key not in se_pairs:  # PK (medicine_id, side_effect): store once
                        se_pairs.add(key)
                        tsv_se.row(mid, v)
                        w_se.add([mid, v])
            if any(clean(row[c]) for c in USE_COLS):
                rows_with_use += 1
            for i, c in enumerate(USE_COLS):
                v = clean(row[c])
                if v:
                    check_safe(v, f"record {mid} {c}")
                    tsv_use.row(mid, str(i), v)
                    w_use.add([mid, str(i), v])
                    n_use += 1
            for i, c in enumerate(SUB_COLS):
                v = clean(row[c])
                if v:
                    check_safe(v, f"record {mid} {c}")
                    tsv_sub.row(mid, str(i), v)
                    w_sub.add([mid, str(i), v])
                    n_sub += 1
            if n_recs % 20000 == 0:
                print(f"  ...{n_recs} records", file=sys.stderr)

    for w in (w_main, w_se, w_sub, w_use):
        w.close()
    for t in (tsv_main, tsv_se, tsv_sub, tsv_use):
        t.close()
    n_se_distinct = len(se_pairs)

    print(f"records read:             {n_recs}")
    print(f"distinct ids:            {len(seen_ids)}")
    print(f"side-effect cells:       {n_se_cells}")
    print(f"side-effect rows (dedup): {n_se_distinct}")
    print(f"substitute rows:         {n_sub}")
    print(f"use rows:                {n_use}")
    print(f"rows w/ >=1 side effect: {rows_with_se}")
    print(f"rows w/ >=1 use:         {rows_with_use}")
    print(f"habit values seen:       {sorted(habits)}")
    if len(seen_ids) != n_recs:
        sys.exit("DUPLICATE IDS DETECTED — aborting")
    print(f"TSV + INSERT files written under {OUT}")

    # ---- 04_load_data_local.sql (fast path) -------------------------
    loader = f"""-- Fast import of the medicine dataset ({n_recs} records, ~3.1M rows total).
-- Run with the working directory = the db/ folder (so the 04_data/*.tsv
-- paths resolve), or edit the INFILE paths to absolute ones.
-- Workbench: allow LOAD DATA LOCAL first (one-time, as root/admin):
--   SET GLOBAL local_infile=ON;
USE delivery_pharmacy;
SET unique_checks=0; SET foreign_key_checks=0; SET autocommit=0;
START TRANSACTION;
LOAD DATA LOCAL INFILE '04_data/medicines.tsv' INTO TABLE medicines
  FIELDS TERMINATED BY '\\t' LINES TERMINATED BY '\\n'
  (medicine_id, name, chemical_class, habit_forming, therapeutic_class, action_class);
LOAD DATA LOCAL INFILE '04_data/side_effects.tsv' INTO TABLE medicine_side_effects
  FIELDS TERMINATED BY '\\t' LINES TERMINATED BY '\\n'
  (medicine_id, side_effect);
LOAD DATA LOCAL INFILE '04_data/substitutes.tsv' INTO TABLE medicine_substitutes
  FIELDS TERMINATED BY '\\t' LINES TERMINATED BY '\\n'
  (medicine_id, position, substitute_name);
LOAD DATA LOCAL INFILE '04_data/uses.tsv' INTO TABLE medicine_uses
  FIELDS TERMINATED BY '\\t' LINES TERMINATED BY '\\n'
  (medicine_id, position, use_description);
COMMIT;
SET unique_checks=1; SET foreign_key_checks=1; SET autocommit=1;
-- Empty fields (the literal 'NA' from the CSV) are encoded as \\N -> NULL.
"""
    with open(os.path.join(BASE, "04_load_data_local.sql"), "w", encoding="utf-8") as f:
        f.write(loader)

    # ---- 04_verify.sql (expected counts embedded) --------------------
    verify = f"""-- Stage 4: verify the import against the source CSV.
-- Expected totals are embedded below (produced by build_imports.py).
USE delivery_pharmacy;

SELECT 'medicines' AS table_name, COUNT(*) AS db_count, {n_recs} AS expected,
       IF(COUNT(*) = {n_recs}, 'OK', 'MISMATCH') AS status FROM medicines
UNION ALL
SELECT 'medicine_side_effects', COUNT(*), {n_se_distinct},
       IF(COUNT(*) = {n_se_distinct}, 'OK', 'MISMATCH') FROM medicine_side_effects
UNION ALL
SELECT 'medicine_substitutes', COUNT(*), {n_sub},
       IF(COUNT(*) = {n_sub}, 'OK', 'MISMATCH') FROM medicine_substitutes
UNION ALL
SELECT 'medicine_uses', COUNT(*), {n_use},
       IF(COUNT(*) = {n_use}, 'OK', 'MISMATCH') FROM medicine_uses
UNION ALL
SELECT 'medicines_with_side_effects', COUNT(*), {rows_with_se},
       IF(COUNT(*) = {rows_with_se}, 'OK', 'MISMATCH')
  FROM (SELECT medicine_id FROM medicine_side_effects GROUP BY medicine_id) t
UNION ALL
SELECT 'medicines_with_uses', COUNT(*), {rows_with_use},
       IF(COUNT(*) = {rows_with_use}, 'OK', 'MISMATCH')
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
"""
    with open(os.path.join(BASE, "04_verify.sql"), "w", encoding="utf-8") as f:
        f.write(verify)

    print("\nDone. Next steps:")
    print(" 1) run 01_schema.sql, 02_seed_regions.sql, 03_seed_pharmacies.sql in Workbench")
    print(" 2) run 04_load_data_local.sql   (or execute 04_data/inserts/*.sql in order)")
    print(" 3) run 04_verify.sql — every status column must read OK")


if __name__ == "__main__":
    main()
