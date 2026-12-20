PASTE BLOCK
Goal: reproducible, isolated-per-client CRM stack (self-hosted Twenty + own Postgres and Redis per client), pinned versions, backup/restore, no per-seat SaaS.
Works (tested locally): compose validates, new-client script, two-client isolation check (15/15 PASS), backup, wipe and restore cycle (PASS), shellcheck clean.
Pushed to branch dev. Hosted GitHub Actions result was NOT confirmed (API returned 404 without login).
Next: open the Actions tab for dev and confirm green; then merge dev into main yourself.
Broken: nothing known.

# HANDOFF

## Goal
See paste block. Public portfolio repo, MIT, author noreply address only.

## Done (VERIFIED)
- stack/docker-compose.yml, stack/.env.example (Twenty v2.74.0, postgres 16.10-alpine, redis 8.0-alpine)
- scripts: new-client, backup, restore, isolation-check, test-restore-cycle, lib
- Makefile, CI workflow, docs/architecture.svg, README, LICENSE, .gitignore
- make check: 15/15 PASS; test-restore-cycle: PASS; shellcheck: exit 0

## In progress
Nothing.

## Broken or unknown
- Hosted CI run result unknown.
- Retention deletion not exercised. Twenty web UI not exercised.

## Decisions and failed approaches
- Isolation check starts only db and redis (enough to prove network/volume isolation, faster).
- Fish shell: heredocs hang; use the editor tool for multi-line files.

## Git state
Branch dev, 7 commits, pushed to origin/dev. Not merged to main.

## How to run tests
make lint; make check; bash scripts/test-restore-cycle.sh

## Exact next step
Confirm the GitHub Actions run for dev is green.

## Do not touch
clients/, backups/ (gitignored, hold secrets and data).
