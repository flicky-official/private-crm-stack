#!/usr/bin/env bash
# Compressed pg_dump of one client's database, with retention.
# Usage: scripts/backup.sh <name>
# Env:   RETENTION_DAYS (default 14), BACKUP_DIR (default <repo>/backups)
# Backups land on the same disk unless you copy them elsewhere.
set -euo pipefail

# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

NAME="${1:-}"
require_client "$NAME"

RETENTION_DAYS="${RETENTION_DAYS:-14}"
if [[ ! "$RETENTION_DAYS" =~ ^[0-9]+$ ]]; then
  echo "RETENTION_DAYS must be a whole number" >&2
  exit 2
fi

OUT_DIR="${BACKUP_DIR:-$ROOT/backups}/$NAME"
mkdir -p "$OUT_DIR"
umask 077

STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT="$OUT_DIR/$NAME-$STAMP.sql.gz"
TMP="$OUT.partial"

# Dump runs inside the db container; credentials come from the container env.
# shellcheck disable=SC2016  # single quotes on purpose: expanded inside the container
dc "$NAME" exec -T db sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" --clean --if-exists --no-owner' \
  | gzip -9 >"$TMP"

# A failed pipeline stops the script here (pipefail), leaving only the .partial file.
gzip -t "$TMP"
mv "$TMP" "$OUT"

# Retention: delete this client's backups older than RETENTION_DAYS.
find "$OUT_DIR" -maxdepth 1 -type f -name "$NAME-*.sql.gz" -mtime +"$RETENTION_DAYS" -delete

echo "backup written: ${OUT#"$ROOT"/}"
