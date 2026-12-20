#!/usr/bin/env bash
# Shared helpers. Source this file; do not execute it.
# shellcheck shell=bash

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# require_client <name>: validates the name and that clients/<name>/.env exists.
require_client() {
  local name="${1:-}"
  if [[ ! "$name" =~ ^[a-z][a-z0-9-]{0,30}$ ]]; then
    echo "invalid or missing client name" >&2
    exit 2
  fi
  if [[ ! -f "$ROOT/clients/$name/.env" ]]; then
    echo "unknown client '$name' (run scripts/new-client.sh $name first)" >&2
    exit 1
  fi
}

# dc <name> <compose args...>: docker compose scoped to one client.
dc() {
  local name="$1"
  shift
  docker compose \
    -p "pcs-$name" \
    --env-file "$ROOT/clients/$name/.env" \
    -f "$ROOT/stack/docker-compose.yml" \
    "$@"
}

# wait_healthy <name> <service> [timeout_seconds]
wait_healthy() {
  local name="$1" svc="$2" timeout="${3:-180}" cid status i
  for ((i = 0; i < timeout; i += 2)); do
    cid="$(dc "$name" ps -q "$svc" 2>/dev/null || true)"
    if [[ -n "$cid" ]]; then
      status="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$cid" 2>/dev/null || true)"
      [[ "$status" == "healthy" ]] && return 0
    fi
    sleep 2
  done
  echo "timeout waiting for $svc of client $name to become healthy" >&2
  return 1
}
