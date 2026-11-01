## UNO-FLIP DevOps Makefile
## Orchestrates Terraform + Ansible for the local KVM lab environment.
## Run from the repo root: make <target>

ANSIBLE_DIR  := ansible
TERRAFORM_DIR := terraform
SCRIPTS_DIR  := scripts
APP_IP       := 192.168.100.10

.PHONY: help up down deploy converge verify lint \
        fail-crash fail-stop fail-drift \
        tf-fmt tf-init tf-plan tf-apply tf-destroy

## Default target: show help
help:
	@echo ""
	@echo "UNO-FLIP DevOps Makefile"
	@echo "========================"
	@echo ""
	@echo "Infrastructure:"
	@echo "  make up          Provision VMs and bootstrap (terraform + ansible site.yml)"
	@echo "  make down        Destroy all VMs (prompts for confirmation)"
	@echo ""
	@echo "Application:"
	@echo "  make deploy      Deploy/update the app (ansible deploy.yml)"
	@echo "  make converge    Force immediate Puppet convergence on all nodes"
	@echo "  make verify      Run smoke tests from control host"
	@echo ""
	@echo "Failure simulations (requires VMs to be up):"
	@echo "  make fail-crash  Scenario A: kill node process (systemd heals)"
	@echo "  make fail-stop   Scenario B: stop service (Puppet heals)"
	@echo "  make fail-drift  Scenario C: corrupt nginx config (Puppet heals)"
	@echo ""
	@echo "CI/Lint:"
	@echo "  make lint        Run all linters locally (terraform fmt, ansible-lint, puppet-lint)"
	@echo ""

## ─── Infrastructure ──────────────────────────────────────────────────────────

up: tf-apply ansible-site
	@echo ""
	@echo "✅ Environment is up!"
	@echo "   Game:   http://$(APP_IP)"
	@echo "   Nagios: http://192.168.100.20/nagios4"

down:
	@echo "⚠️  This will DESTROY all VMs and delete all data on them."
	@read -p "Type 'yes' to confirm: " confirm && [ "$$confirm" = "yes" ] || (echo "Aborted."; exit 1)
	cd $(TERRAFORM_DIR) && terraform destroy -auto-approve

tf-fmt:
	cd $(TERRAFORM_DIR) && terraform fmt -recursive

tf-init:
	cd $(TERRAFORM_DIR) && terraform init

tf-plan:
	cd $(TERRAFORM_DIR) && terraform plan -out tfplan

tf-apply: tf-init
	cd $(TERRAFORM_DIR) && terraform apply -auto-approve
	@echo "⏳ Waiting 60s for cloud-init to complete on VMs..."
	@sleep 60

ansible-site:
	cd $(ANSIBLE_DIR) && ansible-playbook playbooks/site.yml --vault-password-file .vault_pass

## ─── Application ─────────────────────────────────────────────────────────────

deploy:
	cd $(ANSIBLE_DIR) && ansible-playbook playbooks/deploy.yml --vault-password-file .vault_pass

converge:
	cd $(ANSIBLE_DIR) && ansible-playbook playbooks/converge.yml

verify:
	@bash $(SCRIPTS_DIR)/smoke_test.sh $(APP_IP)

## ─── Failure simulations ──────────────────────────────────────────────────────

fail-crash:
	@bash $(SCRIPTS_DIR)/simulate_failure.sh crash

fail-stop:
	@bash $(SCRIPTS_DIR)/simulate_failure.sh stop

fail-drift:
	@bash $(SCRIPTS_DIR)/simulate_failure.sh drift

## ─── Lint ────────────────────────────────────────────────────────────────────

lint: lint-terraform lint-ansible lint-puppet lint-python lint-shell
	@echo "✅ All lint checks passed."

lint-terraform:
	@echo "── Terraform fmt check ──"
	cd $(TERRAFORM_DIR) && terraform fmt -check -recursive

lint-ansible:
	@echo "── ansible-lint ──"
	cd $(ANSIBLE_DIR) && ansible-lint

lint-puppet:
	@echo "── puppet-lint ──"
	puppet-lint puppet/

lint-python:
	@echo "── Python syntax check ──"
	python3 -m py_compile nagios/plugins/check_uno_socketio.py
	python3 -m py_compile nagios/plugins/check_uno_metrics.py

lint-shell:
	@echo "── shellcheck ──"
	shellcheck $(SCRIPTS_DIR)/smoke_test.sh $(SCRIPTS_DIR)/simulate_failure.sh

