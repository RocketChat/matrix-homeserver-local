.DEFAULT_GOAL := help

.PHONY: help
help:
	@echo "Setup commands:"
	@echo "  make setup           - Run all initial setup steps (Root CA install, hosts update, export CA cert var, recommended)"
	@echo "  make install-root-ca - Install Root CA depending on OS"
	@echo "  make apply-hosts     - Add missing entries from project hosts file to /etc/hosts (shows green for added, gray for existing, yellow alert if sudo required)"
	@echo "  make export-ca-cert  - Export NODE_EXTRA_CA_CERTS env var with CA cert path in your shell rc file (zsh/bash)"
	@echo "  make remove-ca-cert  - Remove NODE_EXTRA_CA_CERTS export from your shell rc file (zsh/bash)"
	@echo "\nManagement commands:"
	@echo "  make clean-sqlite    - Remove SQLite data files (hs1 and hs2)"
	@echo "  make clean-mongo     - Remove MongoDB data"
	@echo "  make clean-all       - Run all cleanup commands"
	@echo "  make create-user-hs1 - Create admin user in hs1"
	@echo "  make create-user-hs2 - Create admin user in hs2"
	@echo "  make create-users-hs - Create admin users in hs1 and hs2"
	@echo "  make check-env       - Check if .env exists and required variables are set (auto-creates from .env.example if missing)"
	@echo "\nMatrixRTC calls (see README.md):"
	@echo "  make matrixrtc-build - Build the Rocket.Chat image for rc1 and rc2 from ROCKETCHAT_DIR"
	@echo "  make matrixrtc-up    - Start rc1, rc2, hs1, Element and their LiveKit SFUs, and wait for them"
	@echo "  make matrixrtc-seed  - Create alice@rc1, carol@rc2, elena@hs1 and federated rooms between them"
	@echo "  make matrixrtc-check - Check audio and video of calls in both modes (MODE=, SCENARIO= to narrow)"
	@echo "  make matrixrtc-down  - Stop everything, keeping data"

# Install Root CA depending on OS
.PHONY: install-root-ca
install-root-ca:
	@printf "\033[0;33m+-------------------------------------------------+\033[0m\n"
	@printf "\033[0;33m| May require sudo permissions to edit /etc/hosts |\033[0m\n"
	@printf "\033[0;33m+-------------------------------------------------+\033[0m\n"
	@echo ""

	@if [ "$(shell uname)" = "Darwin" ]; then \
		if security find-certificate -c "mkcert rocketchat" /Library/Keychains/System.keychain > /dev/null 2>&1; then \
			printf "\033[0;32mRoot CA is already installed on MacOS.\033[0m\n"; \
		else \
			echo "Installing Root CA on MacOS..."; \
			sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain traefik/certs/ca/rootCA.crt; \
		fi; \
	elif [ "$(shell uname)" = "Linux" ]; then \
		if [ -f /usr/local/share/ca-certificates/rootCA.crt ] || [ -f /etc/ssl/certs/rootCA.pem ]; then \
			printf "\033[0;32mRoot CA is already installed on Linux.\033[0m\n"; \
		else \
			echo "Installing Root CA on Linux..."; \
			sudo cp traefik/certs/ca/rootCA.crt /usr/local/share/ca-certificates/rootCA.crt; \
			sudo update-ca-certificates; \
		fi; \
	else \
		echo "Unsupported OS. Please install the Root CA manually."; \
	fi

.PHONY: check-env
check-env:
	@if [ ! -f .env ]; then \
		printf "\033[0;33m.env file not found. Creating from .env.example...\033[0m\n"; \
		cp .env.example .env; \
	fi; \
	missing_vars=""; \
	required_vars=`grep -E '^[A-Z0-9_]+=' .env.example | cut -d= -f1`; \
	for var in $$required_vars; do \
		if ! grep -Eq "^$$var=.+" .env; then \
			missing_vars="$$missing_vars $$var"; \
		fi; \
	done; \
	if [ -z "$$missing_vars" ]; then \
		printf "\033[0;32m.env is configured with all required variables and values.\033[0m\n"; \
	else \
		printf "\033[0;31m.env is missing required values for:\033[0m\n"; \
		for var in $$missing_vars; do \
			printf "\033[31m  %s\033[0m\n" "$$var"; \
		done; \
	fi
# Apply entries from the hosts file to the machine's /etc/hosts
.PHONY: apply-hosts
apply-hosts:
	@printf "\033[0;33m+-------------------------------------------------+\033[0m\n"
	@printf "\033[0;33m| May require sudo permissions to edit /etc/hosts |\033[0m\n"
	@printf "\033[0;33m+-------------------------------------------------+\033[0m\n"
	@echo ""

	@while read -r line; do \
		if ! grep -Fxq "$$line" /etc/hosts; then \
			echo "$$line" | sudo tee -a /etc/hosts > /dev/null; \
			printf "\033[0;32mAdded:          %s\033[0m\n" "$$line"; \
		else \
			printf "\033[0;90mAlready exists: %s\033[0m\n" "$$line"; \
		fi; \
	done < hosts

# Remove SQLite data files (hs1 and hs2)
.PHONY: clean-sqlite
clean-sqlite:
	rm -rf hs1/*.db hs1/*.db-* hs1/media_store
	rm -rf hs2/*.db hs2/*.db-* hs2/media_store

# Remove MongoDB data
.PHONY: clean-mongo
clean-mongo:
	rm -rf mongodb/data

# Run all cleanup commands
.PHONY: clean-all
clean-all: clean-sqlite clean-mongo

# Create admin user in hs1
.PHONY: create-user-hs1
create-user-hs1:
	docker exec -it hs1 register_new_matrix_user -u admin -p admin --admin http://localhost:8008 -c /data/homeserver.yaml

# Create admin user in hs2
.PHONY: create-user-hs2
create-user-hs2:
	docker exec -it hs2 register_new_matrix_user -u admin -p admin --admin http://localhost:8008 -c /data/homeserver.yaml

# Create admin users in hs1 and hs2
.PHONY: create-users-hs
create-users-hs: create-user-hs1 create-user-hs2

.PHONY: setup
setup:
	@printf "\033[1;36m\n-> Running: make install-root-ca\033[0m\n\n"
	@$(MAKE) install-root-ca | sed 's/^/  /'
	@printf "\033[1;36m\n-> Running: make export-ca-cert\033[0m\n\n"
	@$(MAKE) export-ca-cert | sed 's/^/  /'
	@printf "\033[1;36m\n-> Running: make apply-hosts\033[0m\n\n"
	@$(MAKE) apply-hosts | sed 's/^/  /'
	@printf "\033[1;36m\n-> Running: make check-env\033[0m\n\n"
	@$(MAKE) check-env | sed 's/^/  /'

# Export the CA cert path as NODE_EXTRA_CA_CERTS in the default shell rc file
.PHONY: export-ca-cert
export-ca-cert:
	@CERT_PATH="$(PWD)/traefik/certs/ca/rootCA.crt"; \
	SHELL_RC=""; \
	if [ "$$SHELL" = "/bin/zsh" ] || [ "$$SHELL" = "/usr/bin/zsh" ]; then \
		SHELL_RC="$$HOME/.zshrc"; \
	elif [ "$$SHELL" = "/bin/bash" ] || [ "$$SHELL" = "/usr/bin/bash" ]; then \
		SHELL_RC="$$HOME/.bashrc"; \
	else \
		echo "Unsupported shell: $$SHELL"; exit 1; \
	fi; \
	if grep -q 'export NODE_EXTRA_CA_CERTS=' "$$SHELL_RC"; then \
		if ! grep -q "export NODE_EXTRA_CA_CERTS=\"$$CERT_PATH\"" "$$SHELL_RC"; then \
			sed -i.bak '/export NODE_EXTRA_CA_CERTS=/d' "$$SHELL_RC"; \
			echo "\nexport NODE_EXTRA_CA_CERTS=\"$$CERT_PATH\"" >> "$$SHELL_RC"; \
			echo "Updated NODE_EXTRA_CA_CERTS in $$SHELL_RC"; \
		else \
			echo "NODE_EXTRA_CA_CERTS is already correctly set in $$SHELL_RC"; \
		fi; \
	else \
		echo "\nexport NODE_EXTRA_CA_CERTS=\"$$CERT_PATH\"" >> "$$SHELL_RC"; \
		echo "Added NODE_EXTRA_CA_CERTS to $$SHELL_RC"; \
	fi

# Remove the NODE_EXTRA_CA_CERTS export from the shell rc file
.PHONY: remove-ca-cert
remove-ca-cert:
	SHELL_RC=""; \
	if [ "$$SHELL" = "/bin/zsh" ] || [ "$$SHELL" = "/usr/bin/zsh" ]; then \
		SHELL_RC="$$HOME/.zshrc"; \
	elif [ "$$SHELL" = "/bin/bash" ] || [ "$$SHELL" = "/usr/bin/bash" ]; then \
		SHELL_RC="$$HOME/.bashrc"; \
	else \
		echo "Unsupported shell: $$SHELL"; exit 1; \
	fi; \
	if grep -q 'export NODE_EXTRA_CA_CERTS=' "$$SHELL_RC"; then \
		sed -i.bak '/export NODE_EXTRA_CA_CERTS=/d' "$$SHELL_RC"; \
		echo "Removed NODE_EXTRA_CA_CERTS from $$SHELL_RC"; \
	else \
		echo "NODE_EXTRA_CA_CERTS not found in $$SHELL_RC"; \
	fi

# MatrixRTC calls between rc1, rc2 and Element (hs1); see "MatrixRTC calls" in README.md.
.PHONY: matrixrtc-build matrixrtc-up matrixrtc-seed matrixrtc-check matrixrtc-down
matrixrtc-build:
	./matrixrtc/build-image.sh

matrixrtc-up:
	./matrixrtc/up.sh

matrixrtc-seed:
	./matrixrtc/seed.sh
	./matrixrtc/seed-interop.sh

MODES ?= compatibility matrix_2_0
matrixrtc-check:
	@for mode in $(if $(MODE),$(MODE),$(MODES)); do \
		./matrixrtc/media-check/run.sh --mode $$mode $(foreach s,$(SCENARIO),--scenario $(s)) || exit 1; \
	done

matrixrtc-down:
	docker compose --profile all down
