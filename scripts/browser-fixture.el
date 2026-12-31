;;; browser-fixture.el --- Owned browser test server -*- lexical-binding: t; -*-
;;; Commentary:
;; Invoked by browser test runners (`--fg-daemon=<name>` preferred so Emacs
;; ignores SIGPIPE natively); no user notes or production listeners.
;;; Code:
(require 'package)
(require 'seq)
(defun denote-web-browser--sigpipe-ignored-p ()
  "Return non-nil if SIGPIPE is ignored in the current process."
  (or (daemonp)
      (not (file-readable-p "/proc/self/status"))
      (with-temp-buffer
        (insert-file-contents "/proc/self/status")
        (when (re-search-forward "^SigIgn:[ \t]+\\([0-9a-fA-F]+\\)" nil t)
          (not (zerop (logand (string-to-number (match-string 1) 16) #x1000)))))))
(when (and noninteractive (not (denote-web-browser--sigpipe-ignored-p)))
  (error "browser-fixture.el requires SIGPIPE ignored; launch with `emacs -Q --fg-daemon=<name> -l scripts/browser-fixture.el'"))
(when-let* ((directory (getenv "DENOTE_WEB_PACKAGE_DIRECTORY")))
  (setq package-user-dir directory))
(package-initialize)
(seq-do (lambda (directory)
          (when (file-directory-p directory) (add-to-list 'load-path directory)))
        (list (expand-file-name "~/src/commonmark-gfm.el")
              (expand-file-name "~/src/webx.el")
              (expand-file-name ".ci-webx" default-directory)
              (expand-file-name "~/src/magit-dash")))
(add-to-list 'load-path default-directory)
(require 'denote-web)
(require 'webx-view)
(require 'magit-dash)
(setq denote-directory (getenv "DENOTE_WEB_TEST_DIRECTORY"))
(setq denote-web-cache-directory nil)
(setq denote-web-allow-mutations t)
(setq denote-web-allow-repo-sync t)
(setq magit-dash-repo-list
      (list (magit-dash-repo--make :name "browser-fixture" :path denote-directory)))
(process-file "git" nil nil nil "init" "-q" denote-directory)
(seq-do
 (lambda (fixture)
   (unless (directory-files denote-directory nil (concat "\\`" (regexp-quote (substring (car fixture) 0 15))))
     (write-region (cdr fixture) nil (expand-file-name (car fixture) denote-directory) nil 'silent)))
 '(("20261226T100000==7a--root__context.org" . "#+title: Root\n* Anchor\n:PROPERTIES:\n:CUSTOM_ID: anchor\n:END:\nRoot body needle\n")
   ("20261226T100001==7a1--child__work.org" . "#+title: Child\n[[denote:20261226T100000::#anchor][Root anchor]]\nChild body\n")
   ("20261226T100002==7a2--second__work.org" . "#+title: Second\nSecond body\n")
   ("20261226T100003==7a10--tenth__done.org" . "#+title: Tenth\nTenth body\n")
   ("20261226T100004--unsequenced__work.org" . "#+title: Unsequenced\nUnsequenced body\n")))
(denote-web-register)
(webx-apps-start :host "127.0.0.1" :port (string-to-number (or (getenv "DENOTE_WEB_TEST_PORT") "0")) :mode 'local-only)
(defun denote-web-browser-markdown-fixture (_request)
  "Create Markdown fixtures only in the owned browser-test directory."
  (with-temp-file (expand-file-name "20261226T110000==9m--yaml__markdown.md" denote-directory)
    (insert "---\ntitle: \"Native YAML note\"\ntags: [markdown]\nidentifier: \"20261226T110000\"\ncustom: metadata-value\n---\n\n# Markdown heading\n\n**Native bold** and `inline code`.\n\n- First item\n- Second item\n\n[Org anchor](denote:20261226T100000::#anchor)\n\n[Unsafe](javascript:alert(1))\n"))
  (with-temp-file (expand-file-name "20261226T110001==9m1--toml__markdown.md" denote-directory)
    (insert "+++\ntitle = \"Native TOML note\"\ntags = [\"markdown\"]\nidentifier = \"20261226T110001\"\n+++\n\n# TOML heading\n\n> Native quotation\n\n```elisp\n(message \"not executed\")\n```\n\n[YAML heading](denote:20261226T110000#markdown-heading)\n"))
  (denote-web-index-build)
  (webx-json '(:created t)))
(let ((app (webx-apps-get 'denote)))
  (push (webx-route 'POST "/component-markdown" #'denote-web-browser-markdown-fixture)
        (webx-app-routes app))
  (push (webx-route
         'GET "/component-workspaces"
         (lambda (_request)
           (webx-html
            (webx-dom-page
             :title "Nested workspace fixture"
             :styles (list (webx-view-stylesheet))
             :body (webx-workspace
                    :id "outer" :navigation "Outer navigation"
                    :content (webx-workspace
                              :id "inner" :navigation "Inner navigation"
                              :content "Nested reading content"))))))
        (webx-app-routes app)))
(write-region (number-to-string (webx-server-port webx-apps--server)) nil
              (getenv "DENOTE_WEB_TEST_READY") nil 'silent)
(unless (daemonp)
  (while t (accept-process-output nil 0.05)))
