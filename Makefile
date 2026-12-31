.NOTPARALLEL:
.PHONY: all sandbox clean help qa-lint qa-bats qa-ci qa-all

PROJECT_DIR ?= $(CURDIR)
UPSTREAM_DIR ?= $(if $(LAB_UPSTREAM_DIR),$(LAB_UPSTREAM_DIR),$(abspath $(PROJECT_DIR)/../HostGrid))
QA_UID ?= $(shell id -u)
QA_GID ?= $(shell id -g)
QA_MAX_CONCURRENT_CONTAINERS ?= 1
QA_PYTHON_IMAGE ?= sinfallas/base-python-uv:3.15@sha256:f6a7cb6b8944065617848b8fe875580e75e0296c318fff4a0465b89f1390610c
QA_BASH_IMAGE ?= sinfallas/base-bash-qa@sha256:9aa9aff39303b33268917378585f1706cfec079a02aaabc6bf29c8df2cd5059d

all:
	@LAB_UPSTREAM_DIR="$(UPSTREAM_DIR)" QA_PYTHON_IMAGE="$(QA_PYTHON_IMAGE)" QA_MAX_CONCURRENT_CONTAINERS="$(QA_MAX_CONCURRENT_CONTAINERS)" ./harness/run-lab.sh --json all

sandbox:
	@LAB_UPSTREAM_DIR="$(UPSTREAM_DIR)" ./harness/run-lab.sh sandbox

clean:
	@./harness/run-lab.sh clean

help:
	@./harness/run-lab.sh help

qa-lint:
	@echo "🔍 [11X] Linting hostgrid-lab Python & Bash harness (Rule Zero)..."
	@bash -euo pipefail -c '\
		[ "$(QA_UID)" != "0" ] || { echo "ERROR: Rule Zero forbids UID 0" >&2; exit 2; }; \
		[ "$(QA_MAX_CONCURRENT_CONTAINERS)" = "1" ] || { echo "ERROR: Rule Zero requires QA_MAX_CONCURRENT_CONTAINERS=1" >&2; exit 2; }; \
		[[ "$(QA_PYTHON_IMAGE)" =~ @sha256:[0-9a-f]{64}$$ ]] || { echo "ERROR: Unpinned QA_PYTHON_IMAGE" >&2; exit 2; }; \
		[[ "$(QA_BASH_IMAGE)" =~ @sha256:[0-9a-f]{64}$$ ]] || { echo "ERROR: Unpinned QA_BASH_IMAGE" >&2; exit 2; }; \
		docker run --rm --restart=no --init --network none --read-only \
			--tmpfs /tmp:rw,noexec,nosuid,nodev,size=128m \
			--security-opt=no-new-privileges:true --cap-drop=ALL \
			--memory=1g --cpus=1 --pids-limit=256 \
			-u "$(QA_UID):$(QA_GID)" -e HOME=/tmp -e RUFF_CACHE_DIR=/tmp/ruff-cache \
			-v "$(PROJECT_DIR):/lab:ro" -w /lab "$(QA_PYTHON_IMAGE)" \
			bash -euo pipefail -c "ruff check harness/verify-lab.py && bandit -q -s B101 -r harness/verify-lab.py"; \
		docker run --rm --restart=no --init --network none --read-only \
			--tmpfs /tmp:rw,noexec,nosuid,nodev,size=128m \
			--security-opt=no-new-privileges:true --cap-drop=ALL \
			--memory=1g --cpus=1 --pids-limit=256 \
			-u "$(QA_UID):$(QA_GID)" -e HOME=/tmp \
			-v "$(PROJECT_DIR):/repo:ro" -w /repo "$(QA_BASH_IMAGE)" \
			bash -euo pipefail -c "shellcheck -x -S warning harness/*.sh"'

qa-bats:
	@echo "🐚 [11X] Running hostgrid-lab BATS self-tests (Rule Zero)..."
	@docker run --rm --restart=no --init --network none --read-only \
		--tmpfs /tmp:rw,exec,nosuid,nodev,size=128m \
		--security-opt=no-new-privileges:true --cap-drop=ALL \
		--memory=1g --cpus=1 --pids-limit=256 \
		-u "$(QA_UID):$(QA_GID)" -e HOME=/tmp \
		-v "$(PROJECT_DIR):/repo:ro" -w /repo "$(QA_BASH_IMAGE)" \
		bats tests/harness.bats

qa-ci: qa-lint qa-bats all
	@echo "✅ [11X] hostgrid-lab full QA + Ground-Truth parity passed."

qa-all: qa-ci
