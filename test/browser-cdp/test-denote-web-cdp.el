;;; test-denote-web-cdp.el --- Pure-Elisp CDP E2E suite for denote-web -*- lexical-binding: t; -*-

;;; Commentary:
;; End-to-end browser suite for `denote-web', driven by `cdp.el' and
;; `webx-test-cdp' against headless Chromium.

;;; Code:

(require 'cl-lib)
(require 'ert)
(require 'seq)
(require 'url-util)
(require 'cdp)
(require 'webx-test-cdp)

(declare-function denote-web-index-build "denote-web-index" ())
(declare-function denote-web-register "denote-web" ())
(declare-function magit-dash-repo--make "magit-dash" (&rest args))
(declare-function webx-app-routes "webx-apps" (app))
(declare-function webx-apps-get "webx-apps" (name))
(declare-function webx-dom-page "webx-dom" (&rest args))
(declare-function webx-html "webx-http" (body &rest args))
(declare-function webx-json "webx-http" (data &rest args))
(declare-function webx-route "webx-http" (method pattern handler &rest args))
(declare-function webx-view-stylesheet "webx-view" ())
(declare-function webx-workspace "webx-view" (&rest args))

(defvar denote-directory)
(defvar denote-web-allow-mutations)
(defvar denote-web-allow-repo-sync)
(defvar denote-web-cache-directory)
(defvar magit-dash-repo-list)

(defvar denote-web-cdp--root
  (expand-file-name "../.." (file-name-directory (or load-file-name buffer-file-name)))
  "Root directory of the denote-web repository.")

(defconst denote-web-cdp--fixture-notes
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

(defun denote-web-cdp--seed-notes (directory)
  "Initialize a git repository and write seed notes into DIRECTORY."
  (process-file "git" nil nil nil "init" "-q" directory)
  (seq-do
   (lambda (fixture)
     (let ((prefix (concat "\\`" (regexp-quote (substring (car fixture) 0 15)))))
       (unless (directory-files directory nil prefix)
         (write-region (cdr fixture) nil
                       (expand-file-name (car fixture) directory)
                       nil 'silent))))
   denote-web-cdp--fixture-notes))

(defun denote-web-cdp--markdown-fixture-handler (_request)
  "Create Markdown fixtures only in the owned browser-test directory."
  (with-temp-file (expand-file-name "20261226T110000==9m--yaml__markdown.md" denote-directory)
    (insert "---\ntitle: \"Native YAML note\"\ntags: [markdown]\nidentifier: \"20261226T110000\"\ncustom: metadata-value\n---\n\n# Markdown heading\n\n**Native bold** and `inline code`.\n\n- First item\n- Second item\n\n[Org anchor](denote:20261226T100000::#anchor)\n\n[Unsafe](javascript:alert(1))\n"))
  (with-temp-file (expand-file-name "20261226T110001==9m1--toml__markdown.md" denote-directory)
    (insert "+++\ntitle = \"Native TOML note\"\ntags = [\"markdown\"]\nidentifier = \"20261226T110001\"\n+++\n\n# TOML heading\n\n> Native quotation\n\n```elisp\n(message \"not executed\")\n```\n\n[YAML heading](denote:20261226T100000#markdown-heading)\n"))
  (denote-web-index-build)
  (webx-json '(:created t)))

(defun denote-web-cdp--workspaces-fixture-handler (_request)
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

(defun denote-web-cdp--fixture-setup (directory)
  "Configure the isolated note DIRECTORY and mount denote-web."
  (setq denote-directory directory
        denote-web-cache-directory nil
        denote-web-allow-mutations t
        denote-web-allow-repo-sync t
        magit-dash-repo-list
        (list (magit-dash-repo--make :name "browser-fixture" :path directory)))
  (denote-web-cdp--seed-notes directory)
  (denote-web-register)
  (let ((app (webx-apps-get 'denote))
        (extra (list (webx-route 'POST "/component-markdown"
                                 #'denote-web-cdp--markdown-fixture-handler)
                     (webx-route 'GET "/component-workspaces"
                                 #'denote-web-cdp--workspaces-fixture-handler))))
    (aset app (cl-struct-slot-offset 'webx-app 'routes)
          (append extra (webx-app-routes app)))))

;;; The 13 E2E tests (run against a single fixture server & Chromium)

(defun dw--test-1-desktop-tree (tr base origin)
  (cdp-with-context (page tr :viewport '(1280 800))
    (cdp-page-goto page (concat base "/"))
    (cdp-page-expect-text page "#denote-cache-status" "synced locally" :contains t)
    (cdp-page-expect-count page "#denote-tree .denote-tree-item" 6)
    (cdp-page-expect-count page "#denote-tree details.denote-tree-branch" 2)
    (cdp-page-expect-count page "#denote-tree .denote-tree-leaf" 4)
    (cdp-page-expect-count page "#denote-tree details.denote-tree-branch[open]" 0)
    (cdp-page-expect-attr page "#denote-tree-cycle" "data-cycle-state" "collapsed")
    (cdp-page-expect-text
     page "details[data-webx-collapse-id=\"20261226T100000\"] .denote-tree-count" "3")
    (cdp-page-expect-count page "#denote-tree .denote-tree-leaf button" 0)
    (cdp-page-click page "#denote-tree-cycle")
    (cdp-page-expect-count page "#denote-tree details.denote-tree-branch[open]" 1)
    (cdp-page-expect-attr page "#denote-tree-cycle" "data-cycle-state" "expanded")
    (cdp-page-click page "#denote-tree-cycle")
    (cdp-page-expect-count page "#denote-tree details.denote-tree-branch[open]" 0)
    (cdp-page-click page "#denote-toggle-library")
    (cdp-page-fill page "#denote-filter" "chld")
    (cdp-page-expect-text page "#denote-status" "1 matching" :contains t)
    (cdp-page-fill page "#denote-filter" "")
    (cdp-page-expect-text page "#denote-status" "5 matching" :contains t)
    (cdp-page-click page "#denote-toggle-library")
    (cdp-page-expect-count page "#denote-tree .denote-tree-item" 6)
    (cdp-page-expect-count page "#denote-tree .dimmed" 0)
    (cdp-page-expect-hidden page "#denote-library")
    (let ((root-sel "details[data-webx-collapse-id=\"20261226T100000\"]")
          (sum-sel "details[data-webx-collapse-id=\"20261226T100000\"] > summary"))
      (cdp-page-expect-attr page root-sel "open" :absent)
      (cdp-page-focus page sum-sel)
      (cdp-page-press page "Space")
      (cdp-page-expect-attr page root-sel "open" :present)
      (cdp-page-reload-wait page)
      (cdp-page-expect-text page "#denote-cache-status" "synced locally" :contains t)
      (cdp-page-expect-attr page root-sel "open" :present)
      (cdp-page-focus page sum-sel)
      (cdp-page-expect-focused page sum-sel)
      (cdp-page-press page "Space")
      (cdp-page-expect-attr page root-sel "open" :absent)
      ;; Ensure the native <details> toggle handler persisted collapse before
      ;; replacing the tree with the filter query.
      (cdp-page-wait-until
       page (lambda ()
              (let ((raw (cdp-page-eval page "localStorage.getItem('denote/denote')")))
                (and (stringp raw) (string-match-p "\"20261226T100000\":false" raw))))
       :message "Expected collapse state persisted to localStorage")
      (cdp-page-click page "#denote-toggle-library")
      (cdp-page-fill page "#denote-filter" "(and +work (not +done))")
      (cdp-page-expect-text page "#denote-status" "3 matching" :contains t)
      (cdp-page-click page "#denote-toggle-library")
      (cdp-page-expect-count page "#denote-tree .dimmed" 1)
      (cdp-page-expect-attr page root-sel "open" :present)
      (cdp-page-click page "#denote-toggle-library")
      (cdp-page-fill page "#denote-filter" "")
      (cdp-page-click page "#denote-toggle-library")
      (cdp-page-expect-attr page root-sel "open" :absent)
      (cdp-page-click page (concat root-sel " button.denote-narrow-btn"))
      (cdp-page-expect-url page "\\?prefix=7a\\'" :regexp t)
      (cdp-page-expect-text page "#denote-tree .denote-tree-breadcrumbs" "7a" :contains t)
      (cdp-page-expect-attr page root-sel "open" :present)
      (cdp-page-click-text page "#denote-tree .denote-tree-breadcrumbs button" "All")
      (cdp-page-expect-url page "\\?prefix=\\'" :regexp t)
      (cdp-page-expect-count page "#denote-tree .denote-tree-breadcrumbs" 0)
      (cdp-page-click page "#denote-toggle-library")
      (cdp-page-fill page "#denote-filter" "(and +work (not +done))")
      (cdp-page-click page "#denote-toggle-library")
      (cdp-page-click-role page "button" "Table" t)
      (cdp-page-expect-count page "#denote-table tbody tr" 3)
      (cdp-page-fill page "#denote-table .denote-table-search input" "")
      (cdp-page-expect-count page "#denote-table tbody tr" 5)
      (cdp-page-expect-count page "#denote-table th" 4)
      (cdp-page-expect-count page "#denote-table th.denote-col-id" 0)
      (cdp-page-click-role page "button" "id" t (cdp-page-by-role-expr "group" "Toggle columns" t))
      (cdp-page-expect-count page "#denote-table th" 5)
      (cdp-page-click-role page "button" "id" t (cdp-page-by-role-expr "group" "Toggle columns" t))
      (cdp-page-expect-count page "#denote-table th" 4)
      (cdp-page-eval page "(() => { window.__copied=''; Object.defineProperty(navigator,'clipboard',{configurable:true,value:{writeText:async t=>{window.__copied=t;}}}); })()")
      (let ((btn-js "Array.from(document.querySelectorAll('#denote-table tbody tr')).find(r => r.textContent.toLowerCase().includes('child'))?.querySelector('.denote-copy-link')"))
        (cdp-page-wait-until
         page (lambda ()
                (let ((a (cdp-page-eval page (format "(%s)?.getAttribute('aria-label')" btn-js))))
                  (and (stringp a) (string-match-p "Copy link" a)))))
        (cdp-page-click-js page btn-js "child copy-link")
        (cdp-page-wait-until
         page (lambda ()
                (equal (cdp-page-eval page (format "(%s)?.getAttribute('data-copied')" btn-js)) "true")))
        (cdp-page-wait-until
         page (lambda ()
                (let ((a (cdp-page-eval page (format "(%s)?.getAttribute('aria-label')" btn-js))))
                  (and (stringp a) (string-match-p "Copied link" a)))))
        (should (equal (cdp-page-eval page "window.__copied")
                       (concat base "/n/20261226T100001"))))
      (cdp-page-click-text page "#denote-table a" "child")
      (cdp-page-expect-text page "#denote-reader" "Child body" :contains t)
      (cdp-page-click-role page "link" "Root anchor" t)
      (cdp-page-expect-url page "100000#anchor\\'" :regexp t)
      (cdp-page-expect-visible page "#anchor")
      (cdp-page-expect-text page "#denote-reader .denote-backlinks" "child" :regexp t)
      (should (cdp-page-go-back page))
      (cdp-page-expect-text page "#denote-reader" "Child body" :contains t)
      ;; Live websocket update via official mutation API
      (let ((resp (cdp-http-request
                   'POST (concat base "/api/notes/20261226T100001/rename")
                   :headers `(("Origin" . ,origin))
                   :json '(:title "Renamed child" :sequence "7a3"))))
        (should (<= 200 (plist-get resp :status) 299)))
      (cdp-page-expect-text page "#denote-reader > h1" "Renamed child" :contains t)
      (let ((st (cdp-http-request 'GET (concat base "/api/repo/status"))))
        (should (eq (plist-get (plist-get st :json) :available) t)))
      (cdp-page-click page "#denote-toggle-library")
      (cdp-page-click-role page "button" "Sync repository" t)
      (cdp-page-click page "#denote-toggle-library")
      (cdp-page-wait-until
       page
       (lambda ()
         (let ((r (cdp-http-request 'GET (concat base "/api/repo/status"))))
           (equal (plist-get (plist-get r :json) :status) "skipped"))))
      (should-not (cdp-page-errors page)))))

(defun dw--test-2-mobile-tabs (tr base _origin)
  (cdp-with-context (page tr :viewport '(390 844))
    (cdp-page-goto page (concat base "/tree/7a"))
    (cdp-page-expect-count page "#denote-tree .denote-tree-item" 4)
    (cdp-page-expect-count page "#denote-tree details.denote-tree-branch" 1)
    (cdp-page-click page "#denote-toggle-library")
    (cdp-page-expect-visible page "#denote-content-search")
    (cdp-page-fill page "#denote-content-query" "needle")
    (cdp-page-click page "#denote-content-search button")
    (cdp-page-expect-count page "#denote-results a" 1)
    (cdp-page-click page "#denote-results a")
    (cdp-page-expect-visible page "#denote-reader")
    (cdp-page-expect-text page "#denote-reader h1" "Root" :contains t)
    (cdp-page-expect-hidden page "#denote-library")
    (cdp-page-click page "#denote-toggle-library")
    (let ((waiter (cdp-page-start-response-waiter
                   page (lambda (r) (equal (plist-get r :url)
                                           (concat base "/api/notes"))))))
      (cdp-page-once-dialog-accept page "Browser capture")
      (cdp-page-click-role page "button" "Capture" t)
      (let ((captured (funcall waiter)))
        (should (<= 200 (plist-get captured :status) 299))))
    (cdp-page-expect-text page "#denote-reader > h1" "Browser capture" :contains t)
    (let ((rejected (cdp-http-request
                     'POST (concat base "/api/notes")
                     :headers '(("Origin" . "https://untrusted.example"))
                     :json '(:title "bad"))))
      (should (= (plist-get rejected :status) 403)))))

(defun dw--test-3-subset-history (tr base _origin)
  (cdp-with-context (page tr :viewport '(1280 800))
    (cdp-page-goto page (concat base "/tree/7a"))
    (cdp-page-expect-count page "#denote-tree .denote-tree-item" 4)
    (cdp-page-click page "#denote-toggle-library")
    (cdp-page-fill page "#denote-scope" "7a2")
    (cdp-page-press page "Tab" "#denote-scope")
    (cdp-page-expect-url page "prefix=7a2\\'" :regexp t)
    (cdp-page-fill page "#denote-scope" "7a")
    (cdp-page-press page "Tab" "#denote-scope")
    (cdp-page-expect-url page "prefix=7a\\'" :regexp t)
    (let ((len (cdp-page-eval page "history.length")))
      (should (cdp-page-go-back page))
      (cdp-page-expect-value page "#denote-scope" "7a2")
      (should (= (cdp-page-eval page "history.length") len))
      (should (cdp-page-go-forward page))
      (cdp-page-expect-value page "#denote-scope" "7a"))))

(defun dw--test-4-hybrid-sidebars (tr base _origin)
  (cdp-with-context (page tr :viewport '(1280 800))
    (cdp-page-goto page (concat base "/"))
    (cdp-page-expect-text page "#denote-cache-status" "synced locally" :contains t)
    (cdp-page-expect-attr page "#denote-toggle-library" "aria-expanded" "false")
    (cdp-page-expect-attr page "#denote-toggle-list" "aria-expanded" "true")
    (cdp-page-click page "#denote-toggle-library")
    (cdp-page-expect-attr page "#denote-toggle-library" "aria-expanded" "true")
    (cdp-page-click page "#denote-toggle-library")
    (cdp-page-expect-attr page "#denote-toggle-library" "aria-expanded" "false")
    (cdp-page-click page "#denote-toggle-list")
    (cdp-page-expect-attr page "#denote-toggle-list" "aria-expanded" "false")
    (cdp-page-reload-wait page)
    (cdp-page-expect-attr page "#denote-toggle-library" "aria-expanded" "false")
    (cdp-page-expect-attr page "#denote-toggle-list" "aria-expanded" "false")
    (cdp-page-click page "#denote-toggle-list")
    (cdp-page-focus page "#denote-command-trigger")
    (cdp-page-press page "Control+k")
    (cdp-page-expect-visible page "#denote-palette")
    (cdp-page-fill page "#denote-palette-query" "Child")
    (cdp-page-press page "Enter")
    (cdp-page-expect-hidden page "#denote-palette")
    (cdp-page-expect-url page "/n/20261226T100001\\'" :regexp t)
    (cdp-page-expect-text page "#denote-reader h1" "child" :regexp t)
    (cdp-page-expect-visible page ".denote-metadata")
    (cdp-page-focus page "#denote-command-trigger")
    (cdp-page-press page "Control+k")
    (cdp-page-press page "Escape")
    (cdp-page-expect-focused page "#denote-command-trigger")
    (let ((fields (cdp-page-eval
                   page
                   "(async () => {
                     const {metadataFields} = await import('/denote/static/reader.mjs');
                     const body = document.createElement('div');
                     body.innerHTML = '<p>:STARTED: :FINISHED:</p>';
                     return metadataFields({id:'fixture',sequence:'',tags:[],filename:'fixture.org'}, body);
                   })()")))
      (should (member '("started" "—") fields))
      (should (member '("finished" "—") fields)))
    (cdp-page-route-abort page "**/api/index.json")
    (cdp-page-reload-wait page)
    (cdp-page-expect-text page "#denote-cache-status" "Offline" :contains t)
    (cdp-page-wait-until
     page (lambda () (> (cdp-page-eval page "document.querySelectorAll('#denote-tree details').length") 0)))
    (cdp-page-unroute page "**/api/index.json")
    (cdp-page-click page "#denote-toggle-library")
    (cdp-page-click page "#denote-refresh")
    (cdp-page-expect-text page "#denote-cache-status" "synced locally" :contains t)
    (should-not (cdp-page-errors page))))

(defun dw--test-5-reader-sanitise (tr base _origin)
  (cdp-with-context (page tr :viewport '(1280 800))
    (cdp-page-goto page (concat base "/"))
    (let ((res (cdp-page-eval
                page
                "(async () => {
                  const {sanitiseBody} = await import('/denote/static/reader.mjs');
                  const body = document.createElement('div');
                  body.innerHTML = '<a id=\"unsafe\" href=\"java&#x09;script:alert(1)\">unsafe</a><a id=\"safe\" href=\"/denote/browse\">safe</a><svg><a href=\"javascript:alert(1)\">svg</a></svg><math></math><base href=\"https://example.invalid\"><p style=\"color:red\" onclick=\"alert(1)\">text</p>';
                  sanitiseBody(body);
                  return {unsafe: body.querySelector('#unsafe').getAttribute('href'),
                          safe: body.querySelector('#safe').getAttribute('href'),
                          removed: body.querySelectorAll('svg,math,base,[onclick],[style]').length};
                })()")))
      (should-not (plist-get res :unsafe))
      (should (equal (plist-get res :safe) "/denote/browse"))
      (should (= (plist-get res :removed) 0)))))

(defun dw--test-6-phone-nav (tr base _origin)
  (cdp-with-context (page tr :viewport '(320 740))
    (cdp-page-goto page (concat base "/"))
    (cdp-page-expect-text page "#denote-cache-status" "synced locally" :contains t)
    (cdp-page-expect-attr page "#denote-toggle-library" "aria-expanded" "false")
    (cdp-page-expect-attr page "#denote-toggle-list" "aria-expanded" "false")
    (cdp-page-expect-hidden page "#denote-library")
    (cdp-page-expect-hidden page "#denote-list-sidebar")
    (should-not (string-match-p "Text view" (cdp-page-inner-text page "body")))
    (should-not (string-match-p "Ctrl\\|⌘\\|Esc\\|Enter Open" (cdp-page-inner-text page "body")))
    (cdp-page-click page "#denote-toggle-library")
    (cdp-page-expect-visible page "#denote-library")
    (cdp-page-click page "#denote-toggle-library")
    (cdp-page-click page "#denote-toggle-list")
    (cdp-page-expect-visible page "#denote-list-sidebar")
    (cdp-page-click-text page "#denote-tree a" "Root")
    (cdp-page-expect-focused page ".denote-reader-heading")
    (cdp-page-expect-attr page "#denote-toggle-list" "aria-expanded" "false")
    (cdp-page-click page "#denote-toggle-list")
    (cdp-page-click page "#denote-toggle-library")
    (let ((waiter (cdp-page-start-response-waiter
                   page (lambda (r) (string-match-p "/api/notes/20261226T100000"
                                                    (plist-get r :url))))))
      (cdp-page-click page "#denote-refresh")
      (funcall waiter))
    (cdp-page-expect-attr page "#denote-toggle-library" "aria-expanded" "true")
    (cdp-page-expect-attr page "#denote-toggle-list" "aria-expanded" "true")
    (cdp-page-click page "#denote-command-trigger")
    (cdp-page-expect-visible page "#denote-palette")
    (should-not (string-match-p "Ctrl\\|⌘\\|Esc\\|Enter" (cdp-page-inner-text page "#denote-palette")))
    (cdp-page-click-role page "button" "Close" t)
    (should (eq (cdp-page-eval page "document.documentElement.scrollWidth <= innerWidth") t))))

(defun dw--test-7-no-js-manual (tr base _origin)
  (cdp-with-context (page tr :js-enabled nil :viewport '(1280 800))
    (cdp-page-goto page (concat base "/"))
    (let ((link-js (cdp-page-by-role-expr "link" "Browse the plain note index" t)))
      (cdp-page-expect-visible-js page link-js)
      (let ((y (cdp-page-eval page (format "(%s).getBoundingClientRect().y" link-js))))
        (should (< y 200)))
      (cdp-page-click-js page link-js "plain note index"))
    (cdp-page-expect-text-js page (cdp-page-by-role-expr "navigation" "Manual navigation" t)
                        "File: Denote" :contains t)
    (cdp-page-expect-count page ".webx-header" 0)
    (cdp-page-expect-count page "script" 0)
    (cdp-page-fill page "#webx-search" "Root")
    (cdp-page-click-role page "button" "Search" t)
    (cdp-page-expect-url page (concat base "/browse?q=Root"))
    (cdp-page-expect-count page ".webx-results > li" 1)
    (cdp-page-click-role page "link" "Root" t)
    (cdp-page-expect-url page (concat base "/read/20261226T100000"))
    (cdp-page-expect-text page "main" "Root body needle" :contains t)))

(defun dw--test-8-resize-defaults (tr base _origin)
  (cdp-with-context (page tr :viewport '(1280 800))
    (cdp-page-goto page (concat base "/"))
    (cdp-page-expect-text page "#denote-cache-status" "synced locally" :contains t)
    (cdp-page-expect-attr page "#denote-toggle-list" "aria-expanded" "true")
    (cdp-page-set-viewport page :width 390 :height 844)
    (cdp-page-expect-attr page "#denote-toggle-list" "aria-expanded" "false")
    (cdp-page-click page "#denote-toggle-list")
    (cdp-page-expect-attr page "#denote-toggle-list" "aria-expanded" "true")
    (cdp-page-set-viewport page :width 1280 :height 800)
    (cdp-page-set-viewport page :width 390 :height 844)
    (cdp-page-expect-attr page "#denote-toggle-list" "aria-expanded" "true")))

(defun dw--test-9-wide-touch (tr base _origin)
  (cdp-with-context (page tr :viewport '(1024 768) :has-touch t :is-mobile t)
    (cdp-page-goto page (concat base "/"))
    (cdp-page-expect-text page "#denote-cache-status" "synced locally" :contains t)
    (cdp-page-expect-attr page "#denote-toggle-library" "aria-expanded" "false")
    (cdp-page-expect-attr page "#denote-toggle-list" "aria-expanded" "false")
    (should-not (string-match-p "Ctrl\\|⌘\\|Esc" (cdp-page-inner-text page "body")))
    (should (equal (cdp-page-eval page "getComputedStyle(document.querySelector('.denote-layout')).display")
                   "flex"))))

(defun dw--test-10-nested-workspaces (tr base _origin)
  (cdp-with-context (page tr :viewport '(1280 800))
    (cdp-page-goto page (concat base "/component-workspaces"))
    (cdp-page-eval
     page
     "(async () => {
       const {createWorkspace} = await import('/_webx/assets/workspace.mjs');
       window.outerWorkspace = createWorkspace({root: document.getElementById('outer')});
       window.innerWorkspace = createWorkspace({root: document.getElementById('inner')});
     })()")
    (cdp-page-expect-visible page "#outer-navigation")
    (cdp-page-expect-visible page "#inner-navigation")
    (cdp-page-click page "#outer-toggle-navigation")
    (cdp-page-expect-hidden page "#outer-navigation")
    (cdp-page-expect-visible page "#inner-navigation")
    (cdp-page-click page "#inner-toggle-navigation")
    (cdp-page-expect-hidden page "#inner-navigation")
    (cdp-page-click page "#outer-toggle-navigation")
    (cdp-page-expect-visible page "#outer-navigation")
    (cdp-page-expect-hidden page "#inner-navigation")))

(defun dw--test-11-markdown (tr base _origin)
  (let ((fixture (cdp-http-request 'POST (concat base "/component-markdown"))))
    (should (<= 200 (plist-get fixture :status) 299)))
  (let* ((yaml (cdp-http-request 'GET (concat base "/api/notes/20261226T110000")))
         (data (plist-get yaml :json)))
    (should (equal (plist-get (plist-get data :note) :title) "Native YAML note"))
    (should (equal (plist-get (plist-get data :frontmatter) :format) "yaml"))
    (should (string-match-p "custom: metadata-value"
                            (plist-get (plist-get data :frontmatter) :source))))
  (cdp-with-context (page tr :viewport '(1280 800))
    (cdp-page-goto page (concat base "/n/20261226T110000"))
    (cdp-page-expect-text page "#denote-reader h1.denote-reader-heading" "Native YAML note")
    (cdp-page-expect-text page ".denote-prose strong" "Native bold")
    (cdp-page-expect-text page ".denote-metadata" "custom: metadata-value" :contains t)
    (should-not (string-match-p "custom: metadata-value" (cdp-page-inner-text page ".denote-prose")))
    (cdp-page-expect-count page ".denote-prose ul li" 2)
    (cdp-page-click-role page "link" "Org anchor" t)
    (cdp-page-expect-visible page "#anchor")
    (cdp-page-goto page (concat base "/n/20261226T110001"))
    (cdp-page-expect-text page ".denote-prose blockquote" "Native quotation" :contains t)
    (cdp-page-expect-text page ".denote-prose pre code" "(message \"not executed\")" :contains t)
    (cdp-page-expect-text page ".denote-metadata" "title = \"Native TOML note\"" :contains t)
    (cdp-page-click-role page "link" "YAML heading" t)
    (cdp-page-expect-visible page "#markdown-heading"))
  (cdp-with-context (plain tr :js-enabled nil :viewport '(390 844))
    (cdp-page-goto plain (concat base "/read/20261226T110000"))
    (cdp-page-expect-text plain "strong" "Native bold")
    (cdp-page-expect-text plain "details pre" "custom: metadata-value" :contains t)
    (cdp-page-expect-count plain "a[href^=\"javascript:\"]" 0)
    (cdp-page-click-role plain "link" "Org anchor" t)
    (cdp-page-expect-url plain "read/20261226T100000#anchor\\'" :regexp t)
    (cdp-page-expect-visible plain "#anchor")))

(defun dw--test-12-fonts (tr base _origin)
  (dolist (width '(1280 320))
    (cdp-with-context (page tr :viewport (list width 850))
      ;; Block fonts in Chromium without pausing application module requests.
      (cdp-network-enable (cdp-page-session page))
      (cdp-send (cdp-page-session page) "Network.setBlockedURLs"
                '(:urls ["https://fonts.googleapis.com/*"
                          "https://fonts.gstatic.com/*"]))
      (cdp-page-goto page (concat base "/n/20261226T100000"))
      (cdp-page-expect-text page ".denote-prose" "Root body" :contains t)
      (let ((sheet-sel "link[rel=stylesheet][href*=\"fonts.googleapis.com/css2\"]"))
        (cdp-page-expect-count page sheet-sel 1)
        (cdp-page-expect-attr page sheet-sel "href" "display=swap" :regexp t))
      (cdp-page-expect-css page ".denote-prose p" "font-family"
                           "Source Serif 4.*serif\\'" :regexp t)
      (cdp-page-eval
       page
       "(() => {
         const body = document.querySelector('#denote-app');
         const probe = document.createElement('div');
         probe.id = 'font-probes'; probe.className = 'denote-prose';
         probe.innerHTML = '<p>Paragraph <a href=\"#\">nested link</a></p><h2>Heading</h2><table><tbody><tr><td>Table cell</td></tr></tbody></table><p><code>inline code</code></p><pre><code>block code</code></pre>';
         body.append(probe);
       })()")
      (dolist (sel '("#font-probes p" "#font-probes a" "#font-probes h2"
                     "#font-probes td" ".denote-reader-heading"))
        (cdp-page-expect-css page sel "font-family"
                             "Source Serif 4.*serif\\'" :regexp t))
      (dolist (sel '("#font-probes code" "#font-probes pre"
                     ".denote-metadata dd" ".denote-sequence"))
        (cdp-page-expect-css page sel "font-family"
                             "Source Code Pro.*monospace\\'" :regexp t))
      (cdp-page-expect-css page "#denote-filter" "font-family"
                           "Source Serif 4.*serif\\'" :regexp t)
      (cdp-page-click page "#denote-theme-trigger")
      (cdp-page-click page "[data-webx-font-choice=\"sans\"]")
      (cdp-page-expect-css page "#denote-filter" "font-family"
                           "Source Sans 3.*sans-serif\\'" :regexp t)
      (cdp-page-click page "[data-webx-font-choice=\"serif\"]")
      (cdp-page-click page "#denote-theme-trigger")
      (let ((fonts (cdp-page-platform-fonts page "#font-probes p")))
        (should-not (seq-some (lambda (font)
                                (eq t (plist-get font :isCustomFont)))
                              fonts))
        (should (seq-some (lambda (f)
                           (and (string-match-p "serif\\|times\\|georgia\\|roman"
                                                (downcase (plist-get f :familyName)))
                                (> (plist-get f :glyphCount) 0)))
                         fonts)))
      (cdp-page-goto page (concat base "/read/20261226T100000"))
      (cdp-page-expect-css page "body" "font-family"
                           "Source Code Pro.*monospace\\'" :regexp t)
      (cdp-page-expect-css page "main p" "font-family"
                           "Source Code Pro.*monospace\\'" :regexp t))))

(defun dw--test-13-new-ui (tr base origin)
  (cdp-with-context (page tr :viewport '(1280 800))
    (cdp-page-goto page (concat base "/"))
    (cdp-page-expect-text page "#denote-cache-status" "synced locally" :contains t)
    (cdp-page-expect-hidden page "#denote-reader")
    (cdp-page-expect-hidden page ".denote-tabs")
    (cdp-page-expect-text page "#denote-toggle-library" "Filter" :contains t)
    (cdp-page-expect-text page "#denote-toggle-table" "Table" :contains t)
    (cdp-page-click page "#denote-theme-trigger")
    (cdp-page-click page "[data-webx-controls-choice=\"icons\"]")
    (cdp-page-expect-attr page "#denote-app" "data-controls-display" "icons")
    (cdp-page-eval page "localStorage.removeItem('denote-controls-display')")
    (cdp-page-reload-wait page)
    (cdp-page-expect-attr page "#denote-app" "data-controls-display" "icons")
    (cdp-page-click page "#denote-theme-trigger")
    (cdp-page-click page "[data-webx-controls-choice=\"both\"]")
    (cdp-page-goto page (concat base "/n/20261226T100002"))
    (cdp-page-expect-text page "#denote-reader h1" "Second" :contains t)
    (cdp-page-expect-count page ".denote-backlinks" 0)
    (cdp-page-expect-count page ".denote-reader-links a" 2)
    (cdp-page-expect-hidden page ".denote-series")
    (cdp-page-click page "#denote-toggle-list")
    (cdp-page-expect-visible page ".denote-series")
    (cdp-page-expect-text page ".denote-series [aria-current=page]" "Second" :contains t)
    (cdp-page-click page "#denote-toggle-list")
    (cdp-page-expect-enabled page "#denote-toggle-table")
    (cdp-page-click page "#denote-toggle-table")
    (cdp-page-expect-disabled page "#denote-toggle-list")
    (cdp-page-click page "#denote-toggle-table")
    (cdp-page-expect-enabled page "#denote-toggle-list")
    (let* ((src-href (cdp-page-eval
                      page
                      "Array.from(document.querySelectorAll('.denote-metadata a')).find(a => a.textContent.trim() === 'src').getAttribute('href')"))
           (decoded (url-unhex-string src-href))
           (src-resp (cdp-http-request 'GET (concat origin src-href))))
      (should (string-match-p "/src/20261226T100002==7a2--second__work\\.org\\'"
                              decoded))
      (should (= (plist-get src-resp :status) 200))
      (should (string-match-p "text/plain"
                              (cdr (assoc "content-type" (plist-get src-resp :headers)))))
      (should (equal (cdr (assoc "x-content-type-options" (plist-get src-resp :headers)))
                     "nosniff")))
    (cdp-page-click page "#denote-command-trigger")
    (cdp-page-fill page "#denote-palette-query" "needle")
    (cdp-page-click page "#denote-palette-content-search")
    (cdp-page-expect-text page "#denote-palette-results button" "Root" :contains t)
    (cdp-page-click page "#denote-palette-close")
    (dolist (width '(1280 320))
      (cdp-page-set-viewport page :width width :height 740)
      (cdp-page-goto page (concat origin "/"))
      (cdp-page-expect-text page ".webx-card .webx-btn" "Open Denote" :contains t)
      (should (eq (cdp-page-eval page "document.documentElement.scrollWidth <= innerWidth") t)))))

(ert-deftest denote-web-cdp-all-13-e2e ()
  "Run all 13 denote-web browser E2E tests in pure Elisp via cdp.el."
  (skip-unless (webx-test-cdp-chrome-available-p))
  (webx-test-cdp-with-fixture
      ((tr base origin)
       :root denote-web-cdp--root
       :setup-fn 'denote-web-cdp--fixture-setup
       :requires '(denote-web webx-view magit-dash)
       :prefix "/denote"
       :daemon-prefix "dw-cdp")
    (webx-test-cdp-run-cases
     "denote-web CDP E2E"
     '(("1-desktop-tree" dw--test-1-desktop-tree)
       ("2-mobile-tabs" dw--test-2-mobile-tabs)
       ("3-subset-history" dw--test-3-subset-history)
       ("4-hybrid-sidebars" dw--test-4-hybrid-sidebars)
       ("5-reader-sanitise" dw--test-5-reader-sanitise)
       ("6-phone-nav" dw--test-6-phone-nav)
       ("7-no-js-manual" dw--test-7-no-js-manual)
       ("8-resize-defaults" dw--test-8-resize-defaults)
       ("9-wide-touch" dw--test-9-wide-touch)
       ("10-nested-workspaces" dw--test-10-nested-workspaces)
       ("11-markdown" dw--test-11-markdown)
       ("12-fonts" dw--test-12-fonts)
       ("13-new-ui" dw--test-13-new-ui))
     tr base origin)))

(provide 'test-denote-web-cdp)
;;; test-denote-web-cdp.el ends here
