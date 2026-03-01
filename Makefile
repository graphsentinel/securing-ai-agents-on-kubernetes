SHELL := /bin/bash
.DEFAULT_GOAL := help

# Colors
GREEN  := \033[0;32m
YELLOW := \033[0;33m
RED    := \033[0;31m
CYAN   := \033[0;36m
NC     := \033[0m

SCRIPTS_DIR := scripts
SCENARIOS_DIR := scenarios

# ──────────────────────────────────────────────────────────
# Deploy targets (idempotent — skips already-running components)
# ──────────────────────────────────────────────────────────

.PHONY: deploy
deploy: ## Deploy full stack (only installs missing components)
	@echo -e "$(CYAN)▸ Deploying full stack (idempotent)...$(NC)"
	@$(SCRIPTS_DIR)/setup.sh all

.PHONY: deploy-cluster
deploy-cluster: ## Create k3d cluster (skipped if kubectl already has a context)
	@$(SCRIPTS_DIR)/setup.sh cluster

.PHONY: deploy-gateway
deploy-gateway: ## Deploy kgateway + agentgateway (skipped if already running)
	@$(SCRIPTS_DIR)/setup.sh gateway

.PHONY: deploy-keycloak
deploy-keycloak: ## Deploy Keycloak OIDC provider (skipped if already running)
	@$(SCRIPTS_DIR)/setup.sh keycloak

.PHONY: deploy-observability
deploy-observability: ## Deploy OTel Collector + Jaeger + Grafana (skipped if already running)
	@$(SCRIPTS_DIR)/setup.sh observability

.PHONY: deploy-mcp-servers
deploy-mcp-servers: ## Deploy MCP test servers (skipped if already running)
	@$(SCRIPTS_DIR)/setup.sh mcp-servers

# ──────────────────────────────────────────────────────────
# Scenario targets
# ──────────────────────────────────────────────────────────

.PHONY: scenarios
scenarios: ## Run all four attack scenarios
	@echo -e "$(CYAN)▸ Running all attack scenarios...$(NC)"
	@$(MAKE) --no-print-directory scenario-1
	@$(MAKE) --no-print-directory scenario-2
	@$(MAKE) --no-print-directory scenario-3
	@$(MAKE) --no-print-directory scenario-4

.PHONY: scenario-1
scenario-1: ## Scenario 1: RBAC bypass attempt
	@echo -e "\n$(YELLOW)━━━ Scenario 1: RBAC Bypass ━━━$(NC)"
	@bash $(SCENARIOS_DIR)/01-rbac-bypass/attack.sh

.PHONY: scenario-2
scenario-2: ## Scenario 2: Tool poisoning attack
	@echo -e "\n$(YELLOW)━━━ Scenario 2: Tool Poisoning ━━━$(NC)"
	@bash $(SCENARIOS_DIR)/02-tool-poisoning/attack.sh

.PHONY: scenario-3
scenario-3: ## Scenario 3: Authentication bypass (token theft & tampering)
	@echo -e "\n$(YELLOW)━━━ Scenario 3: Authentication Bypass ━━━$(NC)"
	@bash $(SCENARIOS_DIR)/03-auth-bypass/attack.sh

.PHONY: scenario-4
scenario-4: ## Scenario 4: Cascading failure (multi-layer attack chain)
	@echo -e "\n$(YELLOW)━━━ Scenario 4: Cascading Failure ━━━$(NC)"
	@bash $(SCENARIOS_DIR)/04-cascading-failure/attack.sh

.PHONY: validate
validate: ## Validate all scenario results (CI-compatible, exits non-zero on failure)
	@echo -e "$(CYAN)▸ Validating scenario results...$(NC)"
	@PASS=0; FAIL=0; \
	for dir in $(SCENARIOS_DIR)/0*/; do \
		name=$$(basename $$dir); \
		if bash $$dir/validate.sh; then \
			echo -e "  $(GREEN)✓ $$name$(NC)"; \
			PASS=$$((PASS+1)); \
		else \
			echo -e "  $(RED)✗ $$name$(NC)"; \
			FAIL=$$((FAIL+1)); \
		fi; \
	done; \
	echo -e "\n$(CYAN)Results: $$PASS passed, $$FAIL failed$(NC)"; \
	[ $$FAIL -eq 0 ]

# ──────────────────────────────────────────────────────────
# Operations
# ──────────────────────────────────────────────────────────

.PHONY: health
health: ## Check all components are running
	@$(SCRIPTS_DIR)/health-check.sh

.PHONY: token
token: ## Get JWT tokens from Keycloak (read-agent + admin-agent)
	@$(SCRIPTS_DIR)/get-token.sh

.PHONY: port-forward
port-forward: ## Forward Grafana (3000), Jaeger (16686), Keycloak (8080)
	@echo -e "$(CYAN)▸ Starting port-forwards...$(NC)"
	@echo -e "  Grafana:  http://localhost:3000  (admin/demo)"
	@echo -e "  Jaeger:   http://localhost:16686"
	@echo -e "  Keycloak: http://localhost:8080  (admin/demo)"
	@kubectl port-forward -n observability svc/grafana 3000:80 &
	@kubectl port-forward -n observability svc/jaeger-query 16686:16686 &
	@kubectl port-forward -n keycloak svc/keycloak 8080:80 &
	@echo -e "$(GREEN)▸ Port-forwards running in background. Use 'make port-forward-stop' to stop.$(NC)"

.PHONY: port-forward-stop
port-forward-stop: ## Stop all port-forwards
	@pkill -f "kubectl port-forward" 2>/dev/null || true
	@echo -e "$(GREEN)▸ Port-forwards stopped.$(NC)"

# ──────────────────────────────────────────────────────────
# Cleanup
# ──────────────────────────────────────────────────────────

.PHONY: clean
clean: ## Remove all deployed components and k3d cluster
	@$(SCRIPTS_DIR)/teardown.sh

# ──────────────────────────────────────────────────────────
# Help
# ──────────────────────────────────────────────────────────

.PHONY: help
help: ## Show this help message
	@echo -e "$(CYAN)Securing AI Agents on Kubernetes — Zero Trust Gateway API Pattern$(NC)"
	@echo ""
	@echo "Usage: make <target>"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  $(GREEN)%-22s$(NC) %s\n", $$1, $$2}'
	@echo ""
	@echo -e "$(YELLOW)Quick start:$(NC)"
	@echo "  make deploy       # Deploy full stack (idempotent)"
	@echo "  make health       # Verify components"
	@echo "  make scenarios    # Run attack scenarios"
	@echo "  make port-forward # Access dashboards"
