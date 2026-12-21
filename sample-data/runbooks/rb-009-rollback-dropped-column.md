# RB-009: Roll back a release that dropped a database column

- Service: applications with a relational database
- Severity: SEV-1
- Escalate to: Database team, before any restore

## Symptoms

- A bad release must be rolled back
- Its migration dropped a column that the previous version still uses

## Before you start

- Don't only redeploy the old version. It expects the dropped column and will fail.
- A down migration can recreate the column, but not its data.
- Don't restore over the live database. It would lose newer writes.

## Fix

Choose one option with the Database team:

**Option A: fix forward.** Preferred when the fix is small and can ship within 1 hour.

**Option B: restore the column, then roll back.**

1. Restore a snapshot or a point in time, just before the migration, into a separate instance.
2. Add the column back to the live database.
3. Copy the column's data from the restored instance.
4. Check row counts, and decide how to fill rows created since the migration.
5. Redeploy the previous version.
6. Delete the restored instance when the incident is closed.

## Prevent

- Use the expand and contract pattern: release only backward-compatible changes, and drop the column in a later release, once no running version uses it.
- Take a snapshot before every destructive migration.
- Test the rollback in staging.
