;;; test-denote-web-cdp.el --- Pure-Elisp CDP E2E suite for denote-web -*- lexical-binding: t; -*-

;;; Commentary:
;; Pure Emacs Lisp port of all 13 Playwright E2E tests in
;; `test/browser/app.pw.mjs', driven by `cdp.el' and headless Chromium.
;; Zero Node.js or Playwright required.

;;; Code:

(require 'cl-lib)
(require 'ert)
(require 'json)
(require 'subr-x)

(let* ((this-dir (file-name-directory (or load-file-name buffer-file-name)))
       (repo-root (expand-file-name "../.." this-dir)))
  (unless (locate-library "cdp")
    (dolist (cdp-dir (list (expand-file-name ".ci-cdp" repo-root)
                           (expand-file-name "~/src/cdp.el")))
      (when (and (not (locate-library "cdp"))
                 (file-directory-p cdp-dir))
        (add-to-list 'load-path cdp-dir)
        (let ((cdp-deps (expand-file-name ".deps" cdp-dir)))
          (when (file-directory-p cdp-deps)
            (dolist (entry (directory-files cdp-deps t "\\`[^.]"))
              (when (file-directory-p entry)
                (add-to-list 'load-path entry)))))))))

(require 'cdp)

(defvar denote-web-cdp--root
  (let* ((this-dir (file-name-directory (or load-file-name buffer-file-name))))
    (expand-file-name "../.." this-dir))
  "Root directory of the denote-web repository.")

(defmacro denote-web-cdp--with-env (&rest body)
  "Start an owned denote-web fixture server and headless Chromium, run BODY.
Binds `base' (\"http://127.0.0.1:PORT/denote\"), `origin', and `tr'."
  (declare (indent 0))
  `(let* ((dir (make-temp-file "denote-web-cdp-" t))
          (ready (concat dir "-ready"))
          (daemon-name (format "dw-cdp-%d-%d" (emacs-pid) (random 1000000)))
          (stderr-buf (generate-new-buffer " *denote-web-cdp-srv*"))
          (default-directory denote-web-cdp--root)
          (process-environment
           (append (list (concat "DENOTE_WEB_TEST_DIRECTORY=" dir)
                         (concat "DENOTE_WEB_TEST_READY=" ready)
                         (concat "XDG_RUNTIME_DIR=" dir))
                   process-environment))
          (proc (make-process
                 :name "denote-web-fixture"
                 :command (list "emacs" "-Q"
                                (concat "--fg-daemon=" daemon-name)
                                "-l" "scripts/browser-fixture.el")
                 :buffer nil
                 :stderr stderr-buf
                 :connection-type 'pipe
                 :noquery t)))
     (unwind-protect
         (progn
           (let ((deadline (+ (float-time) 15.0)))
             (while (and (not (file-exists-p ready))
                         (process-live-p proc)
                         (< (float-time) deadline))
               (accept-process-output proc 0.05)))
           (unless (file-exists-p ready)
             (error "Fixture server did not become ready: %s"
                    (with-current-buffer stderr-buf (buffer-string))))
           (let* ((port (string-trim (with-temp-buffer
                                       (insert-file-contents ready)
                                       (buffer-string))))
                  (origin (concat "http://127.0.0.1:" port))
                  (base (concat origin "/denote")))
             (cdp-with-browser (tr)
               ,@body)))
       (when (process-live-p proc)
         (ignore-errors (signal-process proc 'SIGTERM))
         (let ((dl (+ (float-time) 2.0)))
           (while (and (process-live-p proc) (< (float-time) dl))
             (accept-process-output proc 0.05)))
         (when (process-live-p proc)
           (ignore-errors (delete-process proc))))
       (when (buffer-live-p stderr-buf) (kill-buffer stderr-buf))
       (when (file-exists-p ready) (ignore-errors (delete-file ready)))
       (when (file-directory-p dir) (ignore-errors (delete-directory dir t))))))

(defmacro denote-web-cdp--with-shared-env (&rest body)
  "Run BODY against a single shared fixture server and browser."
  (declare (indent 0))
  `(denote-web-cdp--with-env
     ,@body))

;;; Tiny test-local locator helpers (Playwright role/text/filter equivalents)

(defun dw--click-js (page js-expr &optional description)
  "Wait until JS-EXPR returns a DOM element, then click its center via CDP."
  (let ((box (cdp-page-wait-until
              page
              (lambda ()
                (cdp-page-eval
                 page
                 (format "(() => {
                   const el = (%s);
                   if (!el) return null;
                   el.scrollIntoView({block: 'center', inline: 'center'});
                   const r = el.getBoundingClientRect();
                   if (r.width === 0 && r.height === 0) return null;
                   return {x: r.x, y: r.y, width: r.width, height: r.height};
                 })()" js-expr)))
              :message (format "Element not found/visible: %s"
                               (or description js-expr)))))
    (let* ((x (+ (plist-get box :x) (/ (plist-get box :width) 2.0)))
           (y (+ (plist-get box :y) (/ (plist-get box :height) 2.0)))
           (s (cdp-page-session page)))
      (cdp-input-dispatch-mouse-event s :type "mouseMoved" :x x :y y)
      (cdp-input-dispatch-mouse-event s :type "mousePressed" :x x :y y
                                      :button "left" :click-count 1)
      (cdp-input-dispatch-mouse-event s :type "mouseReleased" :x x :y y
                                      :button "left" :click-count 1))))

(defun dw--by-role-expr (role name &optional exact container-js)
  "Return JS expression matching element with ARIA/implicit ROLE and NAME."
  (let ((tag-sel (pcase role
                   ("button" "button, [role=button]")
                   ("link" "a[href], [role=link]")
                   ("group" "fieldset, [role=group]")
                   ("navigation" "nav, [role=navigation]")
                   (_ (format "[role=%s]" role)))))
    (format "Array.from((%s).querySelectorAll(%s)).find(el => {
      const label = (el.getAttribute('aria-label') || el.textContent || '').trim();
      return %s;
    })"
            (or container-js "document")
            (json-serialize tag-sel)
            (if exact
                (format "label === %s" (json-serialize name))
              (format "label.includes(%s)" (json-serialize name))))))

(defun dw--click-role (page role name &optional exact container-js)
  "Click element matching ROLE and NAME on PAGE."
  (dw--click-js page (dw--by-role-expr role name exact container-js)
                (format "%s %S" role name)))

(defun dw--click-text-in (page selector text &optional exact)
  "Click first element matching SELECTOR containing (or equal to) TEXT."
  (dw--click-js
   page
   (format "Array.from(document.querySelectorAll(%s)).find(el => {
     const t = (el.textContent || '').trim();
     return %s;
   })"
           (json-serialize selector)
           (if exact
               (format "t === %s" (json-serialize text))
             (format "t.toLowerCase().includes(%s)"
                     (json-serialize (downcase text)))))
   (format "%s containing %S" selector text)))

(defun dw--fill-by-label (page label text)
  "Fill input associated with LABEL on PAGE with TEXT."
  (let ((ok (cdp-page-eval
             page
             (format "(() => {
               const lbl = Array.from(document.querySelectorAll('label'))
                 .find(l => l.textContent.trim() === %s);
               const el = lbl && (lbl.htmlFor ? document.getElementById(lbl.htmlFor)
                 : lbl.querySelector('input,textarea'));
               if (!el) return false;
               el.focus(); el.value = %s;
               el.dispatchEvent(new Event('input', {bubbles: true}));
               el.dispatchEvent(new Event('change', {bubbles: true}));
               return true;
             })()" (json-serialize label) (json-serialize text)))))
    (should ok)))

(defun dw--inner-text (page selector)
  "Return `innerText' of SELECTOR on PAGE."
  (cdp-page-eval
   page
   (format "(() => { const el = document.querySelector(%s); return el ? el.innerText : ''; })()"
           (json-serialize selector))))

(defun dw--expect-not-visible-js (page js-expr &optional timeout)
  "Wait until JS-EXPR resolves to null or hidden."
  (cdp-page-wait-until
   page
   (lambda ()
     (cdp-page-eval
      page
      (format "(() => {
        const el = (%s);
        if (!el) return true;
        const st = getComputedStyle(el);
        if (st.display === 'none' || st.visibility === 'hidden') return true;
        const r = el.getBoundingClientRect();
        return r.width === 0 || r.height === 0;
      })()" js-expr)))
   :timeout (or timeout 5.0)
   :message (format "Expected hidden: %s" js-expr)))

(defun dw--expect-visible-js (page js-expr &optional timeout)
  "Wait until JS-EXPR resolves to a visible element."
  (cdp-page-wait-until
   page
   (lambda ()
     (cdp-page-eval
      page
      (format "(() => {
        const el = (%s);
        if (!el) return false;
        const st = getComputedStyle(el);
        if (st.display === 'none' || st.visibility === 'hidden') return false;
        const r = el.getBoundingClientRect();
        return r.width > 0 && r.height > 0;
      })()" js-expr)))
   :timeout (or timeout 5.0)
   :message (format "Expected visible: %s" js-expr)))

(defun dw--expect-text-js (page js-expr expected &optional contains regexp)
  "Wait until element from JS-EXPR matches EXPECTED text."
  (cdp-page-wait-until
   page
   (lambda ()
     (let ((txt (cdp-page-eval
                 page
                 (format "(() => { const el = (%s); return el ? el.textContent : null; })()"
                         js-expr))))
       (when (stringp txt)
         (let ((trimmed (string-trim txt)))
           (cond
            (regexp (string-match-p expected trimmed))
            (contains (string-match-p (regexp-quote expected) txt))
            (t (equal trimmed expected)))))))
   :message (format "Expected %s text matching %S" js-expr expected)))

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
      (dw--click-text-in page "#denote-tree .denote-tree-breadcrumbs button" "All")
      (cdp-page-expect-url page "\\?prefix=\\'" :regexp t)
      (cdp-page-expect-count page "#denote-tree .denote-tree-breadcrumbs" 0)
      (cdp-page-click page "#denote-toggle-library")
      (cdp-page-fill page "#denote-filter" "(and +work (not +done))")
      (cdp-page-click page "#denote-toggle-library")
      (dw--click-role page "button" "Table" t)
      (cdp-page-expect-count page "#denote-table tbody tr" 3)
      (cdp-page-fill page "#denote-table .denote-table-search input" "")
      (cdp-page-expect-count page "#denote-table tbody tr" 5)
      (cdp-page-expect-count page "#denote-table th" 4)
      (cdp-page-expect-count page "#denote-table th.denote-col-id" 0)
      (dw--click-role page "button" "id" t (dw--by-role-expr "group" "Toggle columns" t))
      (cdp-page-expect-count page "#denote-table th" 5)
      (dw--click-role page "button" "id" t (dw--by-role-expr "group" "Toggle columns" t))
      (cdp-page-expect-count page "#denote-table th" 4)
      (cdp-page-eval page "(() => { window.__copied=''; Object.defineProperty(navigator,'clipboard',{configurable:true,value:{writeText:async t=>{window.__copied=t;}}}); })()")
      (let ((btn-js "Array.from(document.querySelectorAll('#denote-table tbody tr')).find(r => r.textContent.toLowerCase().includes('child'))?.querySelector('.denote-copy-link')"))
        (cdp-page-wait-until
         page (lambda ()
                (let ((a (cdp-page-eval page (format "(%s)?.getAttribute('aria-label')" btn-js))))
                  (and (stringp a) (string-match-p "Copy link" a)))))
        (dw--click-js page btn-js "child copy-link")
        (cdp-page-wait-until
         page (lambda ()
                (equal (cdp-page-eval page (format "(%s)?.getAttribute('data-copied')" btn-js)) "true")))
        (cdp-page-wait-until
         page (lambda ()
                (let ((a (cdp-page-eval page (format "(%s)?.getAttribute('aria-label')" btn-js))))
                  (and (stringp a) (string-match-p "Copied link" a)))))
        (should (equal (cdp-page-eval page "window.__copied")
                       (concat base "/n/20261226T100001"))))
      (dw--click-text-in page "#denote-table a" "child")
      (cdp-page-expect-text page "#denote-reader" "Child body" :contains t)
      (dw--click-role page "link" "Root anchor" t)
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
      (dw--click-role page "button" "Sync repository" t)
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
      (dw--click-role page "button" "Capture" t)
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
    (should-not (string-match-p "Text view" (dw--inner-text page "body")))
    (should-not (string-match-p "Ctrl\\|⌘\\|Esc\\|Enter Open" (dw--inner-text page "body")))
    (cdp-page-click page "#denote-toggle-library")
    (cdp-page-expect-visible page "#denote-library")
    (cdp-page-click page "#denote-toggle-library")
    (cdp-page-click page "#denote-toggle-list")
    (cdp-page-expect-visible page "#denote-list-sidebar")
    (dw--click-text-in page "#denote-tree a" "Root")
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
    (should-not (string-match-p "Ctrl\\|⌘\\|Esc\\|Enter" (dw--inner-text page "#denote-palette")))
    (dw--click-role page "button" "Close" t)
    (should (eq (cdp-page-eval page "document.documentElement.scrollWidth <= innerWidth") t))))

(defun dw--test-7-no-js-manual (tr base _origin)
  (cdp-with-context (page tr :js-enabled nil :viewport '(1280 800))
    (cdp-page-goto page (concat base "/"))
    (let ((link-js (dw--by-role-expr "link" "Browse the plain note index" t)))
      (dw--expect-visible-js page link-js)
      (let ((y (cdp-page-eval page (format "(%s).getBoundingClientRect().y" link-js))))
        (should (< y 200)))
      (dw--click-js page link-js "plain note index"))
    (dw--expect-text-js page (dw--by-role-expr "navigation" "Manual navigation" t)
                        "File: Denote" t)
    (cdp-page-expect-count page ".webx-header" 0)
    (cdp-page-expect-count page "script" 0)
    (dw--fill-by-label page "Search" "Root")
    (dw--click-role page "button" "Search" t)
    (dw--click-role page "link" "Root" t)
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
    (should-not (string-match-p "Ctrl\\|⌘\\|Esc" (dw--inner-text page "body")))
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
    (should-not (string-match-p "custom: metadata-value" (dw--inner-text page ".denote-prose")))
    (cdp-page-expect-count page ".denote-prose ul li" 2)
    (dw--click-role page "link" "Org anchor" t)
    (cdp-page-expect-visible page "#anchor")
    (cdp-page-goto page (concat base "/n/20261226T110001"))
    (cdp-page-expect-text page ".denote-prose blockquote" "Native quotation" :contains t)
    (cdp-page-expect-text page ".denote-prose pre code" "(message \"not executed\")" :contains t)
    (cdp-page-expect-text page ".denote-metadata" "title = \"Native TOML note\"" :contains t)
    (dw--click-role page "link" "YAML heading" t)
    (cdp-page-expect-visible page "#markdown-heading"))
  (cdp-with-context (plain tr :js-enabled nil :viewport '(390 844))
    (cdp-page-goto plain (concat base "/read/20261226T110000"))
    (cdp-page-expect-text plain "strong" "Native bold")
    (cdp-page-expect-text plain "details pre" "custom: metadata-value" :contains t)
    (cdp-page-expect-count plain "a[href^=\"javascript:\"]" 0)
    (dw--click-role plain "link" "Org anchor" t)
    (cdp-page-expect-url plain "read/20261226T100000#anchor\\'" :regexp t)
    (cdp-page-expect-visible plain "#anchor")))

(defun dw--test-12-fonts (tr base _origin)
  (dolist (width '(1280 320))
    (cdp-with-context (page tr :viewport (list width 850))
      (cdp-page-route-abort page "https://fonts.googleapis.com/**")
      (cdp-page-route-abort page "https://fonts.gstatic.com/**")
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
        (should (cl-some (lambda (f)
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
  (skip-unless (condition-case nil (cdp-find-chrome-executable) (cdp-error nil)))
  (denote-web-cdp--with-env
    (let ((cases '(("1-desktop-tree" dw--test-1-desktop-tree)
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
                   ("13-new-ui" dw--test-13-new-ui)))
          (failures nil))
      (dolist (entry cases)
        (condition-case err
            (progn
              (funcall (cadr entry) tr base origin)
              (message "PASS %s" (car entry)))
          (error
           (message "FAIL %s: %S" (car entry) err)
           (push (cons (car entry) err) failures))))
      (when failures
        (ert-fail (format "%d/13 denote-web CDP E2E tests failed: %S"
                          (length failures) (nreverse failures)))))))

(provide 'test-denote-web-cdp)
;;; test-denote-web-cdp.el ends here
