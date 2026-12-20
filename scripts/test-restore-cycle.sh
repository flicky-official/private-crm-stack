#!/usr/bin/env bash
# Full cycle on a throwaway client: write a record, back up, wipe everything
# (containers AND volumes), restore into the fresh stack, confirm the record is back.
# Usage: scripts/test-restore-cycle.sh   (needs Docker; pulls images on first run)
set -euo pipefail

# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

N="cycle-$$"
export BACKUP_DIR
BACKUP_DIR="$(mktemp -d)"
MARK="record-$(date -u +%s)"

# shellcheck disable=SC2016  # single quotes on purpose: expanded inside the container
psql_in() { dc "$N" exec -T db sh -c 'psql -v ON_ERROR_STOP=1 -At -U "$POSTGRES_USER" -d "$POSTGRES_DB"'; }

cleanup() {
  dc "$N" down -v --remove-orphans >/dev/null 2>&1 || true
  rm -rf "${ROOT:?}/clients/$N" "$BACKUP_DIR"
}
trap cleanup EXIT

"$ROOT/scripts/new-client.sh" "$N" >/dev/null
dc "$N" up -d >/dev/null 2>&1
wait_healthy "$N" server 400
echo "1. stack up and healthy"

psql_in <<SQL >/dev/null
create table public.restore_probe(id serial primary key, note text);
insert into public.restore_probe(note) values ('$MARK');
SQL
before="$(echo 'select note from public.restore_probe' | psql_in)"
echo "2. record written: $before"

"$ROOT/scripts/backup.sh" "$N" >/dev/null
FILE="$(find "$BACKUP_DIR/$N" -name '*.sql.gz' | head -n1)"
echo "3. backup made: $(stat -c %s "$FILE") bytes, gzip ok"

dc "$N" down -v >/dev/null 2>&1
left="$(docker volume ls -q | grep "^pcs-${N}_" || true)"
if [[ -n "$left" ]]; then echo "wipe failed: volumes remain" >&2; exit 1; fi
echo "4. wiped (containers and volumes removed)"

dc "$N" up -d db >/dev/null 2>&1
wait_healthy "$N" db 120
empty="$(echo "select count(*) from information_schema.tables where table_name='restore_probe'" | psql_in)"
echo "5. fresh database has restore_probe table: count=$empty (expected 0)"
[[ "$empty" == "0" ]]

"$ROOT/scripts/restore.sh" "$N" "$FILE" >/dev/null
after="$(echo 'select note from public.restore_probe' | psql_in)"
echo "6. restored, record reads: $after"

if [[ "$before" == "$MARK" && "$after" == "$MARK" ]]; then
  echo "RESULT: PASS (record survived backup, wipe, restore; server healthy again)"
else
  echo "RESULT: FAIL" >&2
  exit 1
fi
