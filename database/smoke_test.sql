-- Smoke test: execute schema.sql in an empty SQLite database.
-- Then verify tables and foreign keys.
PRAGMA foreign_key_check;
SELECT name FROM sqlite_master WHERE type='table' ORDER BY name;
