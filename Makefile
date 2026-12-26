EMACS ?= emacs
BUN ?= bun
.PHONY: test build-frontend test-frontend
# Supply dependencies with EMACSLOADPATH when running without package activation.
test:
	$(EMACS) -Q --batch -L . -l scripts/run-tests.el
build-frontend:
	$(BUN) run build:eli
test-frontend: build-frontend
	$(BUN) test test/frontend
