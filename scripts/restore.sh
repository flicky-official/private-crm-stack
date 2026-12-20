#!/usr/bin/env bash
# Restore a backup into a client's stack (typically a fresh one).
# Usage: scripts/restore.sh <name> <backup.sql.gz>
# Stops the app, replaces the database contents, starts everything again.
set -euo pipefail

# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

NAME="${1:-}"
FILE="${2:-}"
require_client "$NAME"

if [[ -z "$FILE" || ! -f "$FILE" ]]; then
  echo "usage: $0 <name> <backup.sql.gz>  (file not found)" >&2
  exit 2
fi
gzip -t "$FILE"

# Only the database runs during the restore, so nothing writes while we load.
dc "$NAME" stop server worker >/dev/null 2>&1 || true
dc "$NAME" up -d db
wait_healthy "$NAME" db 120

# The dump was taken with --clean --if-exists, so it replaces existing objects.
# shellcheck disable=SC2016  # single quotes on purpose: expanded inside the container
gzip -dc "$FILE" \
  | dc "$NAME" exec -T db sh -c 'psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"' >/dev/null

dc "$NAME" up -d
wait_healthy "$NAME" server 300

echo "restore complete for client '$NAME'"
