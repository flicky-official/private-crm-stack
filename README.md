# private-crm-stack

![License](https://img.shields.io/badge/license-MIT-6fe3f5?style=flat-square&labelColor=101318)

A reproducible CRM stack where every client gets their own isolated copy: self-hosted [Twenty CRM](https://twenty.com) with its own Postgres and Redis, pinned versions, scripted backup and restore, and no per-seat SaaS fees. One command creates a client, one command starts it, and a check script proves two clients cannot see each other.

![Architecture: two clients as separate boxed stacks](docs/architecture.svg)

## Quickstart

Requirements: Docker with the Compose plugin, `bash`, `openssl`, `gzip`, `make`. Optional: `shellcheck`.

```sh
make client NAME=acme          # writes clients/acme/.env with random secrets (not printed)
make up NAME=acme              # starts Twenty, Postgres, Redis, worker
# find the port: grep TWENTY_PORT clients/acme/.env  ->  http://localhost:<port>

make backup NAME=acme          # backups/acme/acme-<UTC timestamp>.sql.gz
make restore NAME=acme FILE=backups/acme/acme-20260101T000000Z.sql.gz
make down NAME=acme            # stops containers, keeps volumes

make client NAME=other         # a second client gets different ports, network and volumes
make check                     # starts two throwaway clients and runs the isolation checks
```

Other scripts: `scripts/test-restore-cycle.sh` runs the full create, back up, wipe, restore, verify cycle on a throwaway client. `make lint` runs shellcheck and compose validation.

Configuration lives in `clients/<name>/.env` (gitignored). `stack/.env.example` documents every variable with placeholders. `BACKUP_DIR` and `RETENTION_DAYS` (default 14) can be set in the environment when running the backup script.

Pinned versions: Twenty `v2.74.0` (the tag exists on Docker Hub, last updated 2026-12-18), Postgres `16.10-alpine`, Redis `8.0-alpine`.

## Design decisions and tradeoffs

| Decision | Why | Tradeoff |
| --- | --- | --- |
| One compose project per client (`pcs-<name>`) | Separate containers, network and named volumes with no shared state | More containers and RAM per client than a shared database |
| One database server per client, not a shared server with many databases | A bug, bad query or credential leak in one client cannot touch another | Higher fixed cost per client |
| Pinned image tags, checked in CI | Same stack on every machine and rebuild | Upgrades are manual and need a restore test first |
| All ports published on `127.0.0.1` only | Nothing is reachable from the network by accident | You must add your own access path (out of scope here) |
| Ports from a per-client offset, picked at creation time | Two stacks run side by side without clashes | Ports are fixed at creation; the script checks listeners and other clients' env files, not later changes |
| Redis requires a password | Defence in depth if a network is ever shared | One more secret to manage |
| `pg_dump` (plain SQL, gzip) | Simple, readable, tolerant restore | Slower than file-level backups on very large databases; excludes the Twenty file-storage volume |
| Retention by file age (default 14 days) | Predictable disk use | Uses modification time; copy off-host for long-term archives |
| Secrets generated into a mode-600 `.env`, never printed | Keeps them out of terminal history and logs | You must back up the `.env` yourself; `APP_SECRET` is needed to reproduce an install |

## What has been checked

Statuses reflect commands that were actually run on one Linux machine with Docker 29 and Compose 5. Anything not listed is not claimed.

| Claim | Status | Evidence |
| --- | --- | --- |
| Compose file validates with the example env | VERIFIED | `docker compose config -q` exits 0 |
| Compose fails fast when a required variable is missing | VERIFIED | `config` exits 1 and names the missing variables |
| All published ports use `127.0.0.1` | VERIFIED | Config inspected with `jq`; runtime ports checked by `isolation-check.sh` |
| Image tags are pinned | VERIFIED | `config --images` lists only explicit version tags |
| `new-client.sh` creates a mode-600 env file, refuses to overwrite, rejects bad names | VERIFIED | Run manually: exit 0, 1 and 2 respectively |
| Two clients have different volumes and networks, cannot reach each other's Postgres or Redis, and credentials do not cross | VERIFIED | `make check`: 15 of 15 checks PASS, exit 0, no containers or volumes left behind |
| Backup, wipe (containers and volumes), restore brings a record back and the Twenty server is healthy again | VERIFIED | `scripts/test-restore-cycle.sh`: PASS |
| Backup file is valid gzip | VERIFIED | Checked by the script with `gzip -t` |
| shellcheck clean on all scripts | VERIFIED | Exit 0 on shellcheck 0.9.0 (Ubuntu 24.04 package, clean container) and on the current stable container image |
| Retention deletes backups older than the limit | UNVERIFIED | A single `find -mtime` call; not exercised |
| Twenty web UI is usable (sign-up, login, creating records in the UI) | UNVERIFIED | Only the server health endpoint was checked |
| The CI workflow passes on GitHub | UNVERIFIED | Its steps were run locally; the hosted run is not confirmed here |
| Works on macOS, Windows or ARM hosts | UNVERIFIED | Not tried |
| Restore of a large database or across Twenty versions | UNVERIFIED | Only a small fresh database, same version |

## CI

`.github/workflows/ci.yml` runs on pushes to `main` and `dev` and on pull requests: shellcheck, bash syntax, compose validation (with and without variables), loopback-only ports, pinned images, `new-client.sh` behaviour, and a grep for secrets and personal paths.

CI cannot cover: starting the real containers, runtime isolation, backup and restore correctness, whether Twenty itself boots, or upgrades. Those need Docker, images and minutes, so `make check` and `scripts/test-restore-cycle.sh` are run by hand.

## Security notes

- Secrets live in `clients/<name>/.env` only. It is created with mode 600, gitignored, and never printed by the scripts. Do not commit it or paste it into tickets.
- All services bind to `127.0.0.1`. Nothing is exposed to the network by default.
- Putting a client behind a reverse proxy or tunnel is out of scope. If you do, terminate TLS there and never publish Postgres or Redis.
- The repository ships placeholders only (`stack/.env.example`).
- Backups hold all CRM data as plain SQL (compressed, not encrypted). Treat them as sensitive and encrypt them if you copy them off the host.

## Limitations

- Single host. No high availability, no failover.
- No TLS in this repo.
- Backups are written to the same disk as the data unless you copy them elsewhere. A disk failure loses both.
- The Twenty local file-storage volume (uploaded attachments) is not part of the database dump.
- Port offsets are chosen from a range of 100; the helper checks current listeners and other clients' env files only.
- Upgrades are manual: change the pinned tag, back up first, and test a restore.

## License

MIT. See [LICENSE](LICENSE).

