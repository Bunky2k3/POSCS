# Database migrations

This folder holds **incremental** database changes, applied on top of
[`db/schema.sql`](../schema.sql). Use this folder — not `schema.sql` —
whenever you're changing the schema of a database that already has data
you want to keep. `schema.sql` drops and recreates every table, so
re-running it wipes existing data; a migration file only adds the one
change it describes.

## Naming convention

```
V{version}__{change_description}__{github_username}.sql
```

- **`V{version}`** — a plain incrementing integer, always the next
  number after the highest one already in this folder (`V1`, `V2`,
  `V3`, ...). Check the folder before naming yours.
- **`{change_description}`** — short, `snake_case`, describes *what*
  changes (not why). No spaces, no version number repeated here.
- **`{github_username}`** — your GitHub username, so it's obvious at a
  glance who authored the change.
- Separator between the three parts is a **double underscore** (`__`).

**Examples:**
```
V1__add_total_value_to_contracts__ndat2003.sql
V2__add_csat_rating_to_technicalrequests__Huong.sql
V3__add_index_on_enterprise_name__ndat2003.sql
```

**Not okay:**
```
add_total_value.sql                 (missing version + username)
V1_add_total_value__ndat2003.sql    (single underscore after V1)
V1__Add Total Value__ndat2003.sql   (spaces, not snake_case)
v1__add_total_value__ndat2003.sql   (lowercase v)
```

## Workflow for a schema change

1. Look in this folder for the highest existing `V{n}`, pick `n+1`.
2. Create the new file following the naming convention above. Write
   **only** the incremental change (`ALTER TABLE`, `CREATE TABLE`,
   etc.) — never `DROP TABLE` / recreate existing tables here.
3. At the top of the file's SQL, record it in `schema_migrations` so
   it's never accidentally re-applied:
   ```sql
   INSERT INTO schema_migrations (version) VALUES ('V1__add_total_value_to_contracts__ndat2003');
   ALTER TABLE contracts ADD COLUMN total_value DECIMAL(15,2) NULL;
   ```
4. Before running it, check it hasn't already been applied:
   ```sql
   SELECT * FROM schema_migrations WHERE version = 'V1__add_total_value_to_contracts__ndat2003';
   ```
   If that returns a row, skip — it's already applied on this database.
5. Run the file against your local database. If it contains any non-ASCII
   text (Vietnamese, etc.), pass `--default-character-set=utf8mb4` to the
   `mysql` client -- without it, some client setups silently mis-encode
   the file on the way in and you end up with mojibake stored in the DB
   (looks fine in some terminals, breaks everywhere else, including the
   app itself):
   ```bash
   mysql --default-character-set=utf8mb4 -u root -p poscs_db < db/migrations/V3__....sql
   ```
6. **Also apply the same change to `db/schema.sql`** (edit the relevant
   `CREATE TABLE` directly) so a brand-new setup via `schema.sql` still
   ends up matching every applied migration. `schema.sql` and this
   folder must never drift apart.
7. Commit both the new migration file and the updated `schema.sql` in
   the same PR.

## Why both `schema.sql` and `migrations/`?

- **`schema.sql`** — fastest path for a brand-new database (new
  teammate, CI, fresh dev machine): one file, one command, done.
- **`migrations/`** — safe path for a database that already has data:
  applies only the new change, never touches existing rows.

They describe the same end state; `schema.sql` is just a convenience
snapshot that must be kept in sync by hand whenever a migration is
added (see step 6 above).

## Production

The production database (Docker Compose on the VPS, see `deploy/`) starts
empty: no test accounts, no sample customers, contracts or tickets. Four
rules follow from that.

1. **Mark sample-data files.** A migration that only seeds sample or test
   data (demo customers, contracts, tickets, test accounts and anything
   hanging off them) must have this as its **very first line**, before
   any other comment:
   ```sql
   -- poscs:demo-only
   ```
   Production skips every file marked this way. Because the whole file is
   skipped, **never mix sample data with a schema change** in one file:
   put the `ALTER TABLE` / `CREATE TABLE` in one migration and the sample
   rows in a second, marked one. Reference data production also needs
   (roles, departments, provinces, the product catalog...) is not sample
   data and is not marked.

   Marked today: `V9`, `V12`, `V15`, `V30`, `V33`, `V41`, `V46`. Some
   older files (`V28`, `V29`, `V31`, `V32`, `V34`) create tables or
   columns *and* insert sample rows; they predate this rule and stay
   unmarked.

2. **Apply with `deploy/db/migrate.sh`, database first.** On the server,
   run it from the repo root after taking a backup and **before** the new
   code goes live:
   ```bash
   deploy/db/migrate.sh --status   # list what would be applied, change nothing
   deploy/db/migrate.sh            # apply everything not yet in schema_migrations
   ```
   It runs `mysql` as root inside the `mysql` container, applies files in
   numeric order (`V10` after `V9`), skips files already recorded in
   `schema_migrations` and files marked `-- poscs:demo-only`, and stops
   at the first file that fails, removing that file's `schema_migrations`
   row so the next run retries it. MySQL commits every DDL statement on
   its own, so a file that fails halfway may have already changed part of
   the schema: the script does not undo that, fix it by hand (or restore
   the backup) and run again.

   A database freshly built from `schema.sql` has the full structure but
   an empty `schema_migrations`; run `deploy/db/migrate.sh --baseline`
   once to record every existing file without running it. The production
   database is created by `deploy/db/init-prod.sh` (rule 4), which runs
   `--baseline` itself.

   The script refuses to run while the folder contains a `.sql` file
   that breaks the naming convention above (other than the sample
   `V{version}__...` file), so a misnamed migration cannot be silently
   left out.

3. **Within one release, migrations only add.** New columns and new
   tables are fine. Dropping or renaming a column or table that the
   running code still uses must be split over two releases: the first
   stops using it, the second removes it. The database is always updated
   before the code, so for a short while the old code runs on the new
   schema.

4. **A new table starts empty on production; reference tables are
   listed.** `deploy/db/init-prod.sh` creates the production database
   once: the full structure from `schema.sql`, the rows of only the
   tables named in `deploy/db/reference-tables.txt` (roles, departments,
   provinces, the product catalog...), and a single `admin` account with
   a random temporary password. Every other table starts empty. So when
   a migration adds a **reference** table whose seeded rows production
   needs too, seed it in an ordinary (unmarked) migration and in
   `schema.sql`, and add the table name to
   `deploy/db/reference-tables.txt` so later initialisations copy it.
   Any other new table needs nothing: it is left empty by default. A
   listed table must not point (with a non-null foreign key) at a table
   that is not listed; the script stops if it does.
