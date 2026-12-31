EMACS ?= emacs
NODE ?= node
WEBX_DIR ?= ../webx.el

.PHONY: test build-frontend check-frontend lint-frontend test-frontend test-frontend-node test-browser clean

test:
	$(EMACS) -Q --batch -L . -L $(WEBX_DIR) \
	  $$(for f in test/test-*.el; do printf -- "-l %s " "$$f"; done) \
	  -f ert-run-tests-batch-and-exit

build-frontend:
	$(EMACS) -Q --batch -L $(WEBX_DIR) --eval "(progn (require 'webx-build) (princ (webx-build-frontend default-directory)) (terpri))"

check-frontend:
	$(EMACS) -Q --batch -L $(WEBX_DIR) --eval "(progn (require 'webx-build) (princ (webx-check-frontend default-directory)))"

lint-frontend:
	$(EMACS) -Q --batch -L $(WEBX_DIR) --eval "(progn (require 'webx-build) (princ (webx-lint-frontend default-directory)))"

test-frontend:
	$(EMACS) -Q --batch --eval "(package-initialize)" -L $(WEBX_DIR) \
	  --eval "(progn (require 'webx-test-browser) (princ (webx-test-frontend-browser default-directory)) (terpri))"

test-frontend-node:
	$(EMACS) -Q --batch -L $(WEBX_DIR) --eval "(progn (require 'webx-build) (webx-build-frontend-tests default-directory))"
	$(NODE) --test assets/test-dist/*.test.mjs

test-browser:
	$(EMACS) -Q --batch --eval "(package-initialize)" -L $(WEBX_DIR) \
	  -l test/browser-cdp/test-denote-web-cdp.el \
	  -f ert-run-tests-batch-and-exit

clean:
	rm -rf assets/raw assets/test-raw assets/test-dist
