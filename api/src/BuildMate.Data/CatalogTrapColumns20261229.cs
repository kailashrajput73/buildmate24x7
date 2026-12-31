using Microsoft.EntityFrameworkCore;

namespace BuildMate.Data;

/// <summary>Additive product Trap Type and Trap Size columns for databases created before this catalogue change.</summary>
public static class CatalogTrapColumns20261229
{
    public static Task EnsureAsync(AppDbContext db, CancellationToken ct = default)
    {
        if (!db.Database.IsNpgsql()) return Task.CompletedTask;
        return db.Database.ExecuteSqlRawAsync("""
            DO $$
            BEGIN
              IF to_regclass('products') IS NOT NULL THEN
                IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = 'products' AND column_name = 'trap_type') THEN
                  ALTER TABLE products ADD COLUMN trap_type varchar(120) NULL;
                END IF;
                IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = 'products' AND column_name = 'trap_size') THEN
                  ALTER TABLE products ADD COLUMN trap_size varchar(120) NULL;
                END IF;
              END IF;
            END $$;
            """, ct);
    }
}
