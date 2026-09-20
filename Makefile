# Matrix Server Setup Makefile

.PHONY: bootstrap validate up down logs ps shell-synapse shell-npm
default: help

help:
	@echo "Available targets:"
	@echo "  make bootstrap   Generate config files from templates"
	@echo "  make validate    Check required env vars and config files"
	@echo "  make up          Start the stack"
	@echo "  make down        Stop the stack"
	@echo "  make logs        Tail logs"
	@echo "  make ps          Show running services"
	@echo "  make shell-synapse  Open a shell in the Synapse container"
	@echo "  make shell-npm       Open a shell in the Nginx Proxy Manager container"

bootstrap:
	@./scripts/bootstrap.sh

validate:
	@./scripts/validate-config.sh

up:
	@docker compose up -d

down:
	@docker compose down

logs:
	@docker compose logs -f

ps:
	@docker compose ps

shell-synapse:
	@docker compose exec synapse /bin/bash

shell-npm:
	@docker compose exec npm /bin/bash
