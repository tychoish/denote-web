EMACS ?= emacs
BUN ?= bun
.PHONY: bootstrap test check-frontend build-frontend test-frontend

bootstrap: node_modules
	$(BUN) run build:eli

node_modules: package.json bun.lock
	$(BUN) install --frozen-lockfile
	@touch node_modules

# Supply dependencies with EMACSLOADPATH when running without package activation.
test:
	$(EMACS) -Q --batch -L . -l scripts/run-tests.el

check-frontend: node_modules
	$(BUN) run check:eli

build-frontend: node_modules
	$(BUN) run build:eli

test-frontend: build-frontend
	$(BUN) test test/frontend
