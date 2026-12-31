;;; browser-fixture.el --- Owned browser test server -*- lexical-binding: t; -*-
;;; Commentary:
;; Invoked by browser test runners (`--fg-daemon=<name>` preferred so Emacs
;; ignores SIGPIPE natively); no user notes or production listeners.
;;; Code:
(require 'cl-lib)
(require 'package)
(require 'seq)
(require 'subr-x)

(declare-function denote-web-index-build "denote-web-index" ())
(declare-function denote-web-register "denote-web" ())
(declare-function magit-dash-repo--make "magit-dash" (&rest args))
(declare-function webx-app-routes "webx-apps" (app))
(declare-function webx-apps-get "webx-apps" (name))
(declare-function webx-dom-page "webx-dom" (&rest args))
(declare-function webx-html "webx-http" (body &rest args))
(declare-function webx-json "webx-http" (data &rest args))
(declare-function webx-route "webx-http" (method pattern handler &rest args))
(declare-function webx-test-cdp-assert-sigpipe-ignored "webx-test-cdp" (&optional fixture-path))
(declare-function webx-test-cdp-fixture-serve "webx-test-cdp" (&optional env-prefix))
(declare-function webx-view-stylesheet "webx-view" ())
(declare-function webx-workspace "webx-view" (&rest args))

(defvar denote-directory)
(defvar denote-web-allow-mutations)
(defvar denote-web-allow-repo-sync)
(defvar denote-web-cache-directory)
(defvar magit-dash-repo-list)

(defvar denote-web-browser-fixture--root
  (expand-file-name ".." (file-name-directory (or load-file-name buffer-file-name)))
  "Root directory of the denote-web repository.")

(defconst denote-web-browser-fixture--notes
  '(("20261226T100000==7a--root__context.org" .
     "#+title: Root\n* Anchor\n:PROPERTIES:\n:CUSTOM_ID: anchor\n:END:\nRoot body needle\n")
    ("20261226T100001==7a1--child__work.org" .
     "#+title: Child\n[[denote:20261226T100000::#anchor][Root anchor]]\nChild body\n")
    ("20261226T100002==7a2--second__work.org" .
     "#+title: Second\nSecond body\n")
    ("20261226T100003==7a10--tenth__done.org" .
     "#+title: Tenth\nTenth body\n")
    ("20261226T100004--unsequenced__work.org" .
     "#+title: Unsequenced\nUnsequenced body\n"))
  "Seed Org notes written into the isolated browser test directory.")

(defun denote-web-browser-fixture--init-environment ()
  "Initialize package paths and load required libraries for the fixture."
  (when-let* ((directory (getenv "WEBX_TEST_PACKAGE_DIRECTORY")))
    (setq package-user-dir directory))
  (package-initialize)
  (unless (locate-library "denote-web")
    (add-to-list 'load-path denote-web-browser-fixture--root))
  (require 'webx-test-cdp)
  (webx-test-cdp-assert-sigpipe-ignored "scripts/browser-fixture.el")
  (require 'denote-web)
  (require 'webx-view)
  (require 'magit-dash))

(defun denote-web-browser-fixture--seed-notes (directory)
  "Initialize a git repository and write seed notes into DIRECTORY."
  (process-file "git" nil nil nil "init" "-q" directory)
  (seq-do
   (lambda (fixture)
     (let ((prefix (concat "\\`" (regexp-quote (substring (car fixture) 0 15)))))
       (unless (directory-files directory nil prefix)
         (write-region (cdr fixture) nil
                       (expand-file-name (car fixture) directory)
                       nil 'silent))))
   denote-web-browser-fixture--notes))

(defun denote-web-browser-fixture--markdown-handler (_request)
  "Create Markdown fixtures only in the owned browser-test directory."
  (with-temp-file (expand-file-name "20261226T110000==9m--yaml__markdown.md" denote-directory)
    (insert "---\ntitle: \"Native YAML note\"\ntags: [markdown]\nidentifier: \"20261226T110000\"\ncustom: metadata-value\n---\n\n# Markdown heading\n\n**Native bold** and `inline code`.\n\n- First item\n- Second item\n\n[Org anchor](denote:20261226T100000::#anchor)\n\n[Unsafe](javascript:alert(1))\n"))
  (with-temp-file (expand-file-name "20261226T110001==9m1--toml__markdown.md" denote-directory)
    (insert "+++\ntitle = \"Native TOML note\"\ntags = [\"markdown\"]\nidentifier = \"20261226T110001\"\n+++\n\n# TOML heading\n\n> Native quotation\n\n```elisp\n(message \"not executed\")\n```\n\n[YAML heading](denote:20261226T110000#markdown-heading)\n"))
  (denote-web-index-build)
  (webx-json '(:created t)))

(defun denote-web-browser-fixture--workspaces-handler (_request)
  "Render nested workspace components for browser E2E checks."
  (webx-html
   (webx-dom-page
    :title "Nested workspace fixture"
    :styles (list (webx-view-stylesheet))
    :body (webx-workspace
           :id "outer" :navigation "Outer navigation"
           :content (webx-workspace
                     :id "inner" :navigation "Inner navigation"
                     :content "Nested reading content")))))

(defun denote-web-browser-fixture--install-routes ()
  "Attach test-only routes to the registered `denote' webx application."
  (let ((app (webx-apps-get 'denote))
        (extra (list (webx-route 'POST "/component-markdown"
                                 #'denote-web-browser-fixture--markdown-handler)
                     (webx-route 'GET "/component-workspaces"
                                 #'denote-web-browser-fixture--workspaces-handler))))
    (aset app (cl-struct-slot-offset 'webx-app 'routes)
          (append extra (webx-app-routes app)))))

(defun denote-web-browser-fixture-run ()
  "Configure the isolated note directory, mount denote-web, and serve."
  (denote-web-browser-fixture--init-environment)
  (let ((directory (getenv "WEBX_TEST_DIRECTORY")))
    (unless (and directory (not (string-empty-p directory)))
      (error "WEBX_TEST_DIRECTORY must be set"))
    (setq denote-directory directory
          denote-web-cache-directory nil
          denote-web-allow-mutations t
          denote-web-allow-repo-sync t
          magit-dash-repo-list
          (list (magit-dash-repo--make :name "browser-fixture" :path directory)))
    (denote-web-browser-fixture--seed-notes directory)
    (denote-web-register)
    (denote-web-browser-fixture--install-routes)
    (webx-test-cdp-fixture-serve)))

(when (and load-file-name
           (not (bound-and-true-p byte-compile-current-file))
           (or noninteractive (daemonp)))
  (denote-web-browser-fixture-run))

;;; browser-fixture.el ends here
