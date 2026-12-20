SHELL := /bin/bash
.PHONY: client up down backup restore check lint help

help:
	@echo "make client NAME=x            create clients/x/.env"
	@echo "make up NAME=x                start client x"
	@echo "make down NAME=x              stop client x (volumes kept)"
	@echo "make backup NAME=x            compressed pg_dump into backups/x/"
	@echo "make restore NAME=x FILE=f    restore f (.sql.gz) into client x"
	@echo "make check                    two-client isolation check (needs Docker)"
	@echo "make lint                     shellcheck + compose validation"

define need_name
	@test -n "$(NAME)" || { echo "NAME is required, e.g. make $(1) NAME=acme" >&2; exit 2; }
endef

client:
	$(call need_name,client)
	scripts/new-client.sh "$(NAME)"

up:
	$(call need_name,up)
	@test -f "clients/$(NAME)/.env" || { echo "unknown client $(NAME)" >&2; exit 1; }
	docker compose -p "pcs-$(NAME)" --env-file "clients/$(NAME)/.env" -f stack/docker-compose.yml up -d

down:
	$(call need_name,down)
	@test -f "clients/$(NAME)/.env" || { echo "unknown client $(NAME)" >&2; exit 1; }
	docker compose -p "pcs-$(NAME)" --env-file "clients/$(NAME)/.env" -f stack/docker-compose.yml down

backup:
	$(call need_name,backup)
	scripts/backup.sh "$(NAME)"

restore:
	$(call need_name,restore)
	@test -n "$(FILE)" || { echo "FILE is required, e.g. make restore NAME=acme FILE=backups/acme/x.sql.gz" >&2; exit 2; }
	scripts/restore.sh "$(NAME)" "$(FILE)"

check:
	scripts/isolation-check.sh

lint:
	shellcheck scripts/*.sh
	docker compose --env-file stack/.env.example -f stack/docker-compose.yml config -q
