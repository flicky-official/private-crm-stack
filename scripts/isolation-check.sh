#!/usr/bin/env bash
# Starts two throwaway clients and checks that they are isolated.
# Prints PASS/FAIL per check; exits non-zero if any check fails.
# Creates clients "isoa-<pid>" and "isob-<pid>" and removes them (containers, volumes, files) at the end.
set -uo pipefail

# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

A="isoa-$$"
B="isob-$$"
FAILS=0

pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; FAILS=$((FAILS + 1)); }
check() { # check <description> <command...>
  local d="$1"
  shift
  if "$@"; then pass "$d"; else fail "$d"; fi
}

cleanup() {
  for n in "$A" "$B"; do
    if [[ -f "$ROOT/clients/$n/.env" ]]; then
      dc "$n" down -v --remove-orphans >/dev/null 2>&1 || true
      rm -rf "${ROOT:?}/clients/$n"
    fi
  done
}
trap cleanup EXIT

"$ROOT/scripts/new-client.sh" "$A" >/dev/null || exit 1
"$ROOT/scripts/new-client.sh" "$B" >/dev/null || exit 1

# Only the data services are needed to prove network and volume isolation.
for n in "$A" "$B"; do
  dc "$n" up -d db redis >/dev/null 2>&1 || { fail "start $n"; exit 1; }
done
for n in "$A" "$B"; do
  wait_healthy "$n" db 120 || { fail "db of $n healthy"; exit 1; }
  wait_healthy "$n" redis 120 || { fail "redis of $n healthy"; exit 1; }
done

cid() { dc "$1" ps -q "$2"; }
env_val() { grep -E "^$2=" "$ROOT/clients/$1/.env" | cut -d= -f2-; }

# 1. Different compose projects, containers, networks, volumes.
same_set() { [[ -n "$1" && "$1" == "$2" ]]; }
vols_a="$(docker inspect -f '{{range .Mounts}}{{.Name}} {{end}}' "$(cid "$A" db)" "$(cid "$A" redis)" 2>/dev/null | tr ' ' '\n' | sort -u | grep . )"
vols_b="$(docker inspect -f '{{range .Mounts}}{{.Name}} {{end}}' "$(cid "$B" db)" "$(cid "$B" redis)" 2>/dev/null | tr ' ' '\n' | sort -u | grep . )"
overlap="$(comm -12 <(echo "$vols_a") <(echo "$vols_b"))"
# shellcheck disable=SC2016  # single quotes on purpose: $1.. belong to the inner bash -c
check "volumes differ (A has volumes, none shared with B)" bash -c '[[ -n "$1" && -n "$2" && -z "$3" ]]' _ "$vols_a" "$vols_b" "$overlap"

net_a="$(docker inspect -f '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$(cid "$A" db)")"
net_b="$(docker inspect -f '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$(cid "$B" db)")"
# shellcheck disable=SC2016  # single quotes on purpose: $1.. belong to the inner bash -c
check "networks differ" bash -c '[[ -n "$1" && -n "$2" && "$1" != "$2" ]]' _ "$net_a" "$net_b"

# 2. Host ports are loopback-only and unique.
port_bind() {
  local out
  out="$(docker port "$(cid "$1" "$2")" 2>/dev/null)"
  grep -qE '^[0-9]+/tcp -> 127\.0\.0\.1:' <<<"$out"
}
nonloop() {
  local out
  out="$(docker port "$(cid "$1" "$2")" 2>/dev/null | grep -vE -- '-> 127\.0\.0\.1:' || true)"
  [[ -n "$out" ]]
}
for n in "$A" "$B"; do
  for s in db redis; do
    if port_bind "$n" "$s" && ! nonloop "$n" "$s"; then pass "$n/$s published on 127.0.0.1 only"; else fail "$n/$s published on 127.0.0.1 only"; fi
  done
done
# shellcheck disable=SC2016  # single quotes on purpose: $1.. belong to the inner bash -c
check "host ports differ between clients" bash -c '[[ "$1" != "$2" && "$3" != "$4" ]]' _ \
  "$(env_val "$A" POSTGRES_PORT)" "$(env_val "$B" POSTGRES_PORT)" "$(env_val "$A" REDIS_PORT)" "$(env_val "$B" REDIS_PORT)"

# 3. From A's db container, B's db and redis are unreachable (by name and by IP).
ip_b_db="$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$(cid "$B" db)")"
ip_b_redis="$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$(cid "$B" redis)")"
unreachable() { # unreachable <from-client> <host> <port>
  ! docker exec "$(cid "$1" db)" sh -c "nc -z -w 3 $2 $3" >/dev/null 2>&1
}
check "A cannot reach B's Postgres by IP" unreachable "$A" "$ip_b_db" 5432
check "A cannot reach B's Redis by IP" unreachable "$A" "$ip_b_redis" 6379
# shellcheck disable=SC2016  # single quotes on purpose: $1.. belong to the inner bash -c
check "A cannot resolve B's service names (db is A's own)" bash -c '
  a_ip=$(docker exec "$1" getent hosts db | cut -d" " -f1)
  b_ip="$2"
  [[ -n "$a_ip" && "$a_ip" != "$b_ip" ]]' _ "$(cid "$A" db)" "$ip_b_db"

# Sanity: reachability probe works at all (A to its own db), so the checks above are meaningful.
# shellcheck disable=SC2016  # single quotes on purpose: $1 belongs to the inner bash -c
check "probe sanity: A reaches its own Postgres" bash -c 'docker exec "$1" sh -c "nc -z -w 3 127.0.0.1 5432"' _ "$(cid "$A" db)"

# 4. B's credentials do not work on A's database, and data does not leak.
auth_fails() {
  ! docker exec -e PGPASSWORD="$(env_val "$B" POSTGRES_PASSWORD)" "$(cid "$A" db)" \
    psql -h db -U "$(env_val "$A" POSTGRES_USER)" -d "$(env_val "$A" POSTGRES_DB)" -c 'select 1' >/dev/null 2>&1
}
auth_works() { # positive control: A's own password is accepted over the same (non-loopback) path
  docker exec -e PGPASSWORD="$(env_val "$A" POSTGRES_PASSWORD)" "$(cid "$A" db)" \
    psql -h db -U "$(env_val "$A" POSTGRES_USER)" -d "$(env_val "$A" POSTGRES_DB)" -c 'select 1' >/dev/null 2>&1
}
check "probe sanity: A's own Postgres password is accepted" auth_works
check "B's Postgres password is rejected by A" auth_fails

redis_auth_fails() {
  local out
  out="$(docker exec "$(cid "$A" redis)" sh -c "redis-cli -a '$(env_val "$B" REDIS_PASSWORD)' --no-auth-warning ping" 2>/dev/null || true)"
  [[ "$out" != *PONG* ]]
}
check "B's Redis password is rejected by A" redis_auth_fails

docker exec "$(cid "$A" db)" sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -qc "create table iso_marker(v text); insert into iso_marker values ('"'"'only-in-a'"'"')"' >/dev/null 2>&1
no_leak() {
  ! docker exec "$(cid "$B" db)" sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -tc "select 1 from iso_marker"' >/dev/null 2>&1
}
check "marker table written in A does not exist in B" no_leak

echo
if ((FAILS > 0)); then
  echo "RESULT: FAIL ($FAILS failed)"
  exit 1
fi
echo "RESULT: PASS"
