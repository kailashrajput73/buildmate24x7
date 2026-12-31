-- BuildMate — product Trap Type / Trap Size
-- Additive migration: existing product rows remain NULL; no existing values are changed.
-- API startup also applies these columns for existing PostgreSQL databases.
BEGIN;
ALTER TABLE products ADD COLUMN IF NOT EXISTS trap_type varchar(120) NULL;
ALTER TABLE products ADD COLUMN IF NOT EXISTS trap_size varchar(120) NULL;
COMMIT;

SELECT count(*) AS products, count(trap_type) AS with_trap_type,
       count(trap_size) AS with_trap_size FROM products;
