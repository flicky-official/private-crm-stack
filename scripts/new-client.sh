#!/usr/bin/env bash
# Create clients/<name>/.env with random secrets and free ports.
# Secrets are written to the file only and never printed.
# Usage: scripts/new-client.sh <name>
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAME="${1:-}"

if [[ ! "$NAME" =~ ^[a-z][a-z0-9-]{0,30}$ ]]; then
  echo "usage: $0 <name>  (lowercase letters, digits, dashes; starts with a letter; max 31 chars)" >&2
  exit 2
fi

DIR="$ROOT/clients/$NAME"
if [[ -e "$DIR" ]]; then
  echo "refusing to overwrite: client '$NAME' already exists" >&2
  exit 1
fi

# Ports already claimed by other clients (even if their stack is down).
claimed() {
  local f
  for f in "$ROOT"/clients/*/.env; do
    [[ -f "$f" ]] || continue
    grep -E '^(TWENTY|POSTGRES|REDIS)_PORT=' "$f" | cut -d= -f2
  done
}

port_free() {
  local p="$1"
  local taken
  taken="$(claimed)"
  if grep -qx "$p" <<<"$taken"; then return 1; fi
  if (exec 3<>"/dev/tcp/127.0.0.1/$p") 2>/dev/null; then return 1; fi
  return 0
}

# One offset moves all three ports together, so a client is easy to recognise.
BASE_TWENTY=3100
BASE_POSTGRES=5500
BASE_REDIS=6400
OFFSET=-1
for ((i = 0; i < 100; i++)); do
  if port_free $((BASE_TWENTY + i)) && port_free $((BASE_POSTGRES + i)) && port_free $((BASE_REDIS + i)); then
    OFFSET=$i
    break
  fi
done
if ((OFFSET < 0)); then
  echo "no free port offset found in 0..99" >&2
  exit 1
fi

rand() { openssl rand -hex "$1"; }

umask 077
mkdir -p "$DIR"
cat >"$DIR/.env" <<EOF
CLIENT_NAME=$NAME
COMPOSE_PROJECT_NAME=pcs-$NAME
PORT_OFFSET=$OFFSET
TWENTY_PORT=$((BASE_TWENTY + OFFSET))
POSTGRES_PORT=$((BASE_POSTGRES + OFFSET))
REDIS_PORT=$((BASE_REDIS + OFFSET))
SERVER_URL=http://localhost:$((BASE_TWENTY + OFFSET))
POSTGRES_DB=twenty
POSTGRES_USER=twenty
POSTGRES_PASSWORD=$(rand 24)
REDIS_PASSWORD=$(rand 24)
APP_SECRET=$(rand 32)
EOF

echo "created clients/$NAME/.env (secrets generated, not shown)"
echo "ports: twenty=$((BASE_TWENTY + OFFSET)) postgres=$((BASE_POSTGRES + OFFSET)) redis=$((BASE_REDIS + OFFSET)) (127.0.0.1 only)"
