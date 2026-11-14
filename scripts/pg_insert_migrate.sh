#!/usr/bin/env bash
#
# pg_insert_migrate.sh — export/import PostgreSQL data as INSERT statements.
#
# Targets the databases from your \l output:
#   matrix, signal, telegram, whatsapp
#
# Usage:
#   ./pg_insert_migrate.sh export [OUTDIR]
#   ./pg_insert_migrate.sh import <OUTDIR>
#
# Connection uses the standard libpq variables:
#   PGHOST PGPORT PGUSER PGPASSWORD
#
# Optional:
#   DBS="matrix signal telegram whatsapp"   source databases, same target names
#   DB_MAP="matrix:synapse signal:signal"   explicit source:target database
#                                           names (overrides DBS)
#   ROWS_PER_INSERT=500                     rows per multi-row INSERT
#   EXCLUDE_TABLES="user_directory,event_search"   skip data of these tables
#   FULL_BACKUP=1                           also write a pg_dump -Fc safety copy
#   SANITIZE_RESTRICT=1                     drop \restrict/\unrestrict lines
#                                           from dumps (needed for old psql)
#
set -euo pipefail

DBS=${DBS:-"matrix signal telegram whatsapp"}
DB_MAP=${DB_MAP:-}
ROWS_PER_INSERT=${ROWS_PER_INSERT:-500}
EXCLUDE_TABLES=${EXCLUDE_TABLES:-}
FULL_BACKUP=${FULL_BACKUP:-1}
SANITIZE_RESTRICT=${SANITIZE_RESTRICT:-1}

die() { printf 'error: %s\n' "$*" >&2; exit 1; }

need() {
  command -v "$1" >/dev/null 2>&1 || die "$1 not found in PATH"
}

# Since the August 2025 minor releases, pg_dump emits \restrict/\unrestrict
# meta-commands. Older psql clients (for example the one in postgres:16.4)
# reject them with "invalid command \restrict". Our dumps are self-produced and
# trusted, so dropping those lines is safe.
strip_restrict() {
  if [[ $SANITIZE_RESTRICT == 1 ]]; then
    awk '!/^\\restrict( |$)/ && !/^\\unrestrict( |$)/'
  else
    cat
  fi
}

# Build PAIRS as an array of "source:target" entries. Export always reads the
# source name; import writes to the target name. Without DB_MAP every database
# keeps its name on both sides.
if [[ -n $DB_MAP ]]; then
  read -r -a PAIRS <<<"$DB_MAP"
else
  read -r -a _dbs <<<"$DBS"
  PAIRS=()
  for _db in "${_dbs[@]}"; do
    PAIRS+=("$_db:$_db")
  done
  unset _db _dbs
fi

for _pair in "${PAIRS[@]}"; do
  [[ $_pair == *:* && -n ${_pair%%:*} && -n ${_pair#*:} ]] \
    || die "invalid DB_MAP entry '$_pair' (expected source:target)"
done
unset _pair

# ---------------------------------------------------------------- export ----
do_export() {
  local out=${1:-pg-inserts-$(date +%Y%m%d-%H%M%S)}
  mkdir -p "$out"

  local -a exclude_opts=()
  if [[ -n $EXCLUDE_TABLES ]]; then
    local -a tables
    IFS=',' read -r -a tables <<<"$EXCLUDE_TABLES"
    local t
    for t in "${tables[@]}"; do
      exclude_opts+=("--exclude-table-data=public.$t")
    done
  fi

  printf 'pg_dump: %s\n' "$(pg_dump --version)"
  printf 'server:  %s\n' "$(psql -Atqc 'select version()' -d postgres)"

  local pair src dst
  for pair in "${PAIRS[@]}"; do
    src=${pair%%:*}
    dst=${pair#*:}
    printf '\n=== exporting %s ===\n' "$src"
    [[ $src == "$dst" ]] || printf '  target name: %s\n' "$dst"

    # Schema first, so the dump can be restored into an empty database.
    pg_dump --schema-only \
            --no-owner --no-privileges --no-tablespaces \
            --quote-all-identifiers \
            --dbname="$src" \
            >"$out/$src.schema.sql"

    # Data as INSERT statements, column names included.
    pg_dump --data-only \
            --column-inserts \
            --rows-per-insert="$ROWS_PER_INSERT" \
            --no-owner --no-privileges --no-tablespaces \
            --quote-all-identifiers \
            "${exclude_opts[@]}" \
            --dbname="$src" \
            | gzip -c >"$out/$src.data.sql.gz"

    # Optional full binary backup, useful as a fallback.
    if [[ $FULL_BACKUP == 1 ]]; then
      pg_dump --format=custom \
              --no-owner --no-privileges \
              --dbname="$src" \
              >"$out/$src.full.dump"
    fi

    printf '  schema: %s\n' "$(du -h "$out/$src.schema.sql" | cut -f1)"
    printf '  data:   %s (gzipped)\n' "$(du -h "$out/$src.data.sql.gz" | cut -f1)"
  done

  # Reset every serial/identity sequence to max(column) after import.
  cat >"$out/reset_sequences.sql" <<'SQL'
DO $$
DECLARE
    r      record;
    max_id bigint;
BEGIN
    FOR r IN
        SELECT
            tn.nspname      AS schema_name,
            t.relname       AS table_name,
            a.attname       AS column_name,
            s.oid::regclass AS seq_name
        FROM pg_class s
        JOIN pg_depend d
          ON d.objid      = s.oid
         AND d.classid    = 'pg_class'::regclass
         AND d.refclassid = 'pg_class'::regclass
         AND d.deptype    IN ('a', 'i')
        JOIN pg_class t
          ON t.oid = d.refobjid
        JOIN pg_namespace tn
          ON tn.oid = t.relnamespace
        JOIN pg_attribute a
          ON a.attrelid = t.oid
         AND a.attnum   = d.refobjsubid
        WHERE s.relkind = 'S'
          AND t.relkind IN ('r', 'p')
          AND tn.nspname NOT IN ('pg_catalog', 'information_schema')
    LOOP
        EXECUTE format('SELECT max(%I) FROM %I.%I',
                       r.column_name, r.schema_name, r.table_name)
           INTO max_id;

        IF max_id IS NULL THEN
            PERFORM setval(r.seq_name, 1, false);
        ELSE
            PERFORM setval(r.seq_name, max_id, true);
        END IF;
    END LOOP;
END
$$;
SQL

  ( cd "$out" && sha256sum ./* >SHA256SUMS )
  printf '\nexport complete: %s\n' "$out"
}

# ---------------------------------------------------------------- import ----
do_import() {
  local dir=${1:-}
  [[ -n $dir && -d $dir ]] || die "usage: $0 import <export_dir>"

  local pair src dst
  for pair in "${PAIRS[@]}"; do
    src=${pair%%:*}
    dst=${pair#*:}

    [[ -f "$dir/$src.schema.sql" ]] || die "missing $dir/$src.schema.sql"
    [[ -f "$dir/$src.data.sql.gz" ]] || die "missing $dir/$src.data.sql.gz"

    if [[ $src == "$dst" ]]; then
      printf '\n=== importing %s ===\n' "$dst"
    else
      printf '\n=== importing %s -> %s ===\n' "$src" "$dst"
    fi

    local tables
    tables=$(psql -d "$dst" -Atqc \
      "select count(*) from pg_tables
        where schemaname not in ('pg_catalog', 'information_schema')")
    [[ $tables == 0 ]] || die "$dst is not empty ($tables tables); refusing to import"

    printf '  applying schema\n'
    strip_restrict <"$dir/$src.schema.sql" \
      | psql -v ON_ERROR_STOP=1 --single-transaction -d "$dst" -f -

    # Disable FK/trigger checks while loading; dependency order is not
    # guaranteed in a data-only dump.
    printf '  loading rows\n'
    {
      printf 'SET session_replication_role = replica;\n'
      gunzip -c "$dir/$src.data.sql.gz" | strip_restrict
      printf 'SET session_replication_role = DEFAULT;\n'
    } | psql -v ON_ERROR_STOP=1 --single-transaction -d "$dst"

    printf '  resetting sequences\n'
    psql -v ON_ERROR_STOP=1 -d "$dst" -f "$dir/reset_sequences.sql"

    printf '  analyzing\n'
    psql -v ON_ERROR_STOP=1 -d "$dst" -c "ANALYZE;"
  done

  printf '\nimport complete\n'
}

# ------------------------------------------------------------------ main ----
need psql
need gzip

case ${1:-} in
  export) shift; need pg_dump; do_export "${1:-}" ;;
  import) shift; do_import "${1:-}" ;;
  *) die "usage: $0 {export [OUTDIR] | import <OUTDIR>}" ;;
esac
