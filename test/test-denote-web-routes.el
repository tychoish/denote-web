;;; test-denote-web-routes.el --- Mounted route tests -*- lexical-binding: t; -*-
;;; Commentary:
;; Temporary files and a private registry isolate application state.
;;; Code:
(require 'ert)
(require 'denote-web)
(require 'webx-server)

(ert-deftest denote-web-routes-canonical-json-and-missing-note ()
  (let ((directory (make-temp-file "denote-web-routes-" t))
        (denote-web-index--ids (make-hash-table :test #'equal))
        (denote-web-index--sequences (make-hash-table :test #'equal)))
    (unwind-protect
        (let ((denote-directory directory))
          (setf (map-elt denote-web-index--ids "20261226T090000")
                '(:id "20261226T090000" :title "Test" :sequence "7a" :tags ("work")))
          (setf (map-elt denote-web-index--sequences "7a") '("20261226T090000"))
          (let ((redirect (webx-dispatch
                           (denote-web-routes)
                           (webx-request-create :method 'GET :path "/seq/7a" :prefix "/notes"))))
            (should (= 302 (webx-response-status redirect)))
            (should (equal "/notes/n/20261226T090000"
                           (cdr (assoc "Location" (webx-response-headers redirect))))))
          (should (= 404 (webx-response-status
                          (webx-dispatch (denote-web-routes)
                                         (webx-request-create :method 'GET :path "/n/missing")))))
          (let* ((response (denote-web-routes-index nil))
                 (json (json-parse-string (webx-response-body response))))
            (should (= 1 (length (map-elt json "notes")))))
          (should (= 400 (webx-response-status
                          (denote-web-routes-search (webx-request-create))))))
      (delete-directory directory t))))

(ert-deftest denote-web-routes-async-literal-search ()
  (skip-unless (executable-find "rg"))
  (let* ((directory (make-temp-file "denote-web-search-" t))
         (denote-directory directory)
         (path (expand-file-name "20261226T090000--test.org" directory))
         (denote-web-index--paths (make-hash-table :test #'equal))
         (result nil)
         (request (webx-request-create :query '(("q" . "needle[")))))
    (unwind-protect
        (progn
          (write-region "A literal needle[ in text" nil path nil 'silent)
          (setf (map-elt denote-web-index--paths path) "20261226T090000")
          (setf (webx-request-state request)
                (list :webx-respond (lambda (_req response) (setq result response))))
          (should (eq :async (denote-web-routes-search request)))
          (let ((deadline (+ (float-time) 5)))
            (while (and (not result) (< (float-time) deadline))
              (accept-process-output nil 0.05)))
          (should result)
          (should (string-match-p "20261226T090000" (webx-response-body result))))
      (delete-directory directory t))))

(ert-deftest denote-web-routes-async-literal-search-with-plain-grep ()
  (skip-unless (executable-find "grep"))
  (let* ((directory (make-temp-file "denote-web-search-" t))
         (denote-directory directory)
         (path (expand-file-name "20261226T090000--test.org" directory))
         (denote-web-index--paths (make-hash-table :test #'equal))
         (result nil)
         (request (webx-request-create :query '(("q" . "needle[")))))
    (unwind-protect
        (progn
          (write-region "A literal needle[ in text" nil path nil 'silent)
          (setf (map-elt denote-web-index--paths path) "20261226T090000")
          (setf (webx-request-state request)
                (list :webx-respond (lambda (_req response) (setq result response))))
          (should (eq :async
                      (cl-letf (((symbol-function 'executable-find)
                                 (lambda (program &rest _)
                                   (and (equal program "grep") "/usr/bin/grep"))))
                        (denote-web-routes-search request))))
          (let ((deadline (+ (float-time) 5)))
            (while (and (not result) (< (float-time) deadline))
              (accept-process-output nil 0.05)))
          (should result)
          (should (string-match-p "20261226T090000" (webx-response-body result))))
      (delete-directory directory t))))

(ert-deftest denote-web-routes-async-literal-search-finds-untracked-git-files ()
  (skip-unless (executable-find "git"))
  (let* ((directory (make-temp-file "denote-web-search-" t))
         (denote-directory directory)
         (path (expand-file-name "20261226T090000--test.org" directory))
         (denote-web-index--paths (make-hash-table :test #'equal))
         (result nil)
         (request (webx-request-create :query '(("q" . "needle")))))
    (unwind-protect
        (progn
          (should (zerop (process-file "git" nil nil nil "init" "-q" directory)))
          (write-region "A needle in text" nil path nil 'silent)
          (setf (map-elt denote-web-index--paths path) "20261226T090000")
          (setf (webx-request-state request)
                (list :webx-respond (lambda (_req response) (setq result response))))
          (should (eq :async
                      (cl-letf (((symbol-function 'executable-find)
                                 (lambda (program &rest _)
                                   (and (equal program "git") "/usr/bin/git"))))
                        (denote-web-routes-search request))))
          (let ((deadline (+ (float-time) 5)))
            (while (and (not result) (< (float-time) deadline))
              (accept-process-output nil 0.05)))
          (should result)
          (should (string-match-p "20261226T090000" (webx-response-body result))))
      (delete-directory directory t))))

(ert-deftest denote-web-routes-saved-views-keep-tag-semantics ()
  (should (equal "+work" (denote-web-routes--filter-text "work")))
  (should (equal "(and +work (not +done))"
                 (denote-web-routes--filter-text '(and "work" (not "done"))))))

(ert-deftest denote-web-routes-source-serves-raw-and-blocks-traversal ()
  (let* ((directory (make-temp-file "denote-web-src-" t))
         (path (expand-file-name "20261227T100000--raw.org" directory))
         (denote-web-index--ids (make-hash-table :test #'equal)))
    (unwind-protect
        (progn
          (write-region "#+title: Raw\nBody text\n" nil path nil 'silent)
          (setf (map-elt denote-web-index--ids "20261227T100000")
                (list :id "20261227T100000" :title "Raw" :path path))
          (let ((ok (webx-dispatch
                     (denote-web-routes)
                     (webx-request-create :method 'GET
                                          :path "/src/20261227T100000--raw.org"))))
            (should (= 200 (webx-response-status ok)))
            (should (equal "text/plain; charset=utf-8"
                           (cdr (assoc "Content-Type" (webx-response-headers ok)))))
            (should (equal "nosniff"
                           (cdr (assoc "X-Content-Type-Options" (webx-response-headers ok)))))
            (should (equal path (webx-response-file ok))))
          (should (= 404 (webx-response-status
                          (webx-dispatch
                           (denote-web-routes)
                           (webx-request-create :method 'GET
                                                :path "/src/unknown.org")))))
          (should-not (denote-web-routes--find-by-filename "../etc/passwd"))
          (should-not (denote-web-routes--find-by-filename "a/b.org"))
          (should-not (denote-web-routes--find-by-filename "..")))
      (delete-directory directory t))))

(ert-deftest denote-web-routes-shell-ui-controls-and-cookie ()
  (let ((directory (make-temp-file "denote-web-shell-" t))
        (denote-web-index--ids (make-hash-table :test #'equal))
        (denote-web-display-persistence 'both))
    (unwind-protect
        (let* ((denote-directory directory)
               (resp (denote-web-routes-shell
                      (webx-request-create :prefix "/denote"
                                           :headers '((:COOKIE . "denote-controls-display=icons")))))
               (html (webx-response-body resp)))
          (should (string-search "data-controls-display=\"icons\"" html))
          (should (string-search "data-full-width=\"true\"" html))
          (should (string-search "webx-main webx-main--full-bleed" html))
          (should (string-search "data-show-series=\"when-tree-hidden\"" html))
          (should (string-search "class=\"webx-brand\" href=\"/denote/\"" html))
          (should (string-search ">Tree<" html))
          (should-not (string-search ">Notes<" html))
          (should (string-search "id=\"denote-text-link\"" html))
          (should (string-search "href=\"/denote/browse\"" html))
          (should (string-search ">Filter<" html))
          (should (string-search "id=\"denote-toggle-table\"" html))
          (should (string-search "data-webx-controls-choice=\"icons\"" html))
          (should (string-search "data-webx-controls-choice=\"labels\"" html))
          (should (string-search "data-webx-controls-choice=\"both\"" html))
          (should (string-search "id=\"denote-opt-metadata\"" html))
          (should-not (string-search "Choose a note or use Find a note" html))
          (should-not (string-search "data-webx-tab=\"search\"" html))
          (should-not (string-search "id=\"denote-search\"" html)))
      (delete-directory directory t))))

(ert-deftest denote-web-routes-shell-configurable-width ()
  (let ((directory (make-temp-file "denote-web-width-" t))
        (denote-web-index--ids (make-hash-table :test #'equal))
        (denote-web-full-width nil)
        (denote-web-content-max-width "78ch"))
    (unwind-protect
        (let* ((denote-directory directory)
               (resp (denote-web-routes-shell
                      (webx-request-create :prefix "/denote")))
               (html (webx-response-body resp)))
          (should (string-search "data-full-width=\"false\"" html))
          (should (string-search "<main class=\"webx-main\">" html))
          (should-not (string-search "<main class=\"webx-main webx-main--full-bleed\"" html))
          (should (string-search "--denote-reader-max-width:78ch" html)))
      (delete-directory directory t))))

(ert-deftest denote-web-routes-note-logs-telemetry-and-suppresses-webx-log ()
  (let* ((directory (make-temp-file "denote-web-note-log-" t))
         (path (expand-file-name "20261227T120000==7a--café.org" directory))
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-allow-mutations nil)
         (denote-web-allow-repo-sync t)
         (denote-web-include-unsequenced nil)
         (logx-events nil)
         (html "<p>café</p>")
         (note (list :id "20261227T120000" :title "Café" :sequence "7a"
                     :path path :tags '("notes")))
         (other (list :id "20261227T120001" :title "Other" :sequence "7b"
                      :path path :tags '("notes"))))
    (unwind-protect
        (progn
          (write-region "#+title: Café\ncafé\n" nil path nil 'silent)
          (setf (map-elt denote-web-index--ids "20261227T120000") note)
          (cl-letf (((symbol-function 'logx--emit-event)
                     (lambda (level cat msg _src data)
                       (push (list :level level :cat cat :msg msg :data data)
                             logx-events)))
                    ((symbol-function 'denote-web-render-backlinks)
                     (lambda (_id) (list other)))
                    ((symbol-function 'denote-web-render-breadcrumbs)
                     (lambda (_id) (list note other)))
                    ((symbol-function 'denote-web-render-series)
                     (lambda (_id) (list note other other)))
                    ((symbol-function 'denote-web-render-frontmatter)
                     (lambda (_id) '(:title "Café")))
                    ((symbol-function 'denote-web-render-note)
                     (lambda (_id _prefix) html)))
            ;; 200 with :request-start set.
            (let* ((req (webx-request-create
                         :method 'GET
                         :path "/api/notes/20261227T120000"
                         :prefix "/denote"
                         :query '(("view" . "full") ("hl" . "1"))
                         :params '(("id" . "20261227T120000"))
                         :state (list :request-id "req-uuid-1"
                                      :request-start (- (float-time) 0.015))))
                   (resp (denote-web-routes-note req))
                   (event (car logx-events))
                   (msg (plist-get event :msg))
                   (data (plist-get event :data))
                   (expected-payload (string-bytes (webx-response-body resp)))
                   (expected-html (string-bytes (encode-coding-string html 'utf-8))))
              (should (= 200 (webx-response-status resp)))
              (should (eq t (plist-get (webx-request-state req) :suppress-log)))
              (should (= 1 (length logx-events)))
              (should (eq 'info (plist-get event :level)))
              (should (eq 'denote-web (plist-get event :cat)))
              (should (string-match-p
                       (format "\\`Served note 20261227T120000 (dur:[0-9]+\\.[0-9]\\{2\\}ms size:%dB html:%dB backlinks:1 series:3 prefix:/denote repo_sync:true unsequenced:false query:view=full&hl=1)\\'"
                               expected-payload expected-html)
                       msg))
              (should (equal "req-uuid-1" (plist-get data :request-id)))
              (should (equal "20261227T120000" (plist-get data :note-id)))
              (should (= 200 (plist-get data :status)))
              (should (equal "/denote" (plist-get data :prefix)))
              (should (numberp (plist-get data :duration_ms)))
              (should (= expected-payload (plist-get data :payload_bytes)))
              (should (= expected-html (plist-get data :html_bytes)))
              (should (= 1 (plist-get data :backlinks)))
              (should (= 2 (plist-get data :breadcrumbs)))
              (should (= 3 (plist-get data :series)))
              (should (eq :false (plist-get data :mutations)))
              (should (eq t (plist-get data :repo_sync)))
              (should (eq :false (plist-get data :include_unsequenced)))
              (should (equal "view=full&hl=1" (plist-get data :query))))
            ;; 200 without :request-start omits dur: from msg.
            (let* ((req (webx-request-create
                         :method 'GET
                         :path "/api/notes/20261227T120000"
                         :params '(("id" . "20261227T120000"))
                         :state (list :request-id "req-uuid-2")))
                   (resp (denote-web-routes-note req))
                   (event (car logx-events))
                   (msg (plist-get event :msg))
                   (data (plist-get event :data)))
              (should (= 200 (webx-response-status resp)))
              (should (eq t (plist-get (webx-request-state req) :suppress-log)))
              (should-not (string-search "dur:" msg))
              (should-not (plist-get data :duration_ms)))
            ;; 404 warns with id and dur, and does not suppress webx logging.
            (let* ((req (webx-request-create
                         :method 'GET
                         :path "/api/notes/missing"
                         :prefix "/denote"
                         :params '(("id" . "missing"))
                         :state (list :request-id "req-uuid-3"
                                      :request-start (- (float-time) 0.005))))
                   (resp (denote-web-routes-note req))
                   (event (car logx-events))
                   (msg (plist-get event :msg))
                   (data (plist-get event :data)))
              (should (= 404 (webx-response-status resp)))
              (should-not (plist-get (webx-request-state req) :suppress-log))
              (should (eq 'warn (plist-get event :level)))
              (should (string-match-p
                       "\\`Note not found missing (dur:[0-9]+\\.[0-9]\\{2\\}ms)\\'"
                       msg))
              (should (equal "missing" (plist-get data :note-id)))
              (should (= 404 (plist-get data :status)))
              (should (numberp (plist-get data :duration_ms))))))
      (delete-directory directory t))))

(ert-deftest denote-web-routes-note-truncates-long-query-in-logs ()
  (let* ((directory (make-temp-file "denote-web-note-query-" t))
         (path (expand-file-name "20261227T120000--long.org" directory))
         (denote-web-index--ids (make-hash-table :test #'equal))
         (note (list :id "20261227T120000" :title "Long" :sequence "7a"
                     :path path :tags '("notes")))
         (logx-events nil))
    (unwind-protect
        (progn
          (write-region "#+title: Long\nbody\n" nil path nil 'silent)
          (setf (map-elt denote-web-index--ids "20261227T120000") note)
          (cl-letf (((symbol-function 'logx--emit-event)
                     (lambda (level cat msg _src data)
                       (push (list :level level :cat cat :msg msg :data data)
                             logx-events)))
                    ((symbol-function 'denote-web-render-backlinks) #'ignore)
                    ((symbol-function 'denote-web-render-breadcrumbs) #'ignore)
                    ((symbol-function 'denote-web-render-series) #'ignore)
                    ((symbol-function 'denote-web-render-frontmatter) #'ignore)
                    ((symbol-function 'denote-web-render-note)
                     (lambda (_id _prefix) "<p>body</p>")))
            ;; 120-char query: truncated to 80 chars in :msg, kept intact in :query.
            (let* ((medium-val (make-string 118 ?a))
                   (medium-raw (concat "q=" medium-val))
                   (req (webx-request-create
                         :method 'GET
                         :path "/api/notes/20261227T120000"
                         :query (list (cons "q" medium-val))
                         :params '(("id" . "20261227T120000")))))
              (denote-web-routes-note req)
              (let* ((event (car logx-events))
                     (msg (plist-get event :msg))
                     (data (plist-get event :data))
                     (expected-msg-query (concat (substring medium-raw 0 77) "...")))
                (should (= 80 (length expected-msg-query)))
                (should (string-search (concat "query:" expected-msg-query ")") msg))
                (should (equal medium-raw (plist-get data :query)))))
            ;; 320-char query: truncated to 80 in :msg and 256 in :query.
            (let* ((huge-val (make-string 318 ?b))
                   (huge-raw (concat "q=" huge-val))
                   (req (webx-request-create
                         :method 'GET
                         :path "/api/notes/20261227T120000"
                         :query (list (cons "q" huge-val))
                         :params '(("id" . "20261227T120000")))))
              (denote-web-routes-note req)
              (let* ((event (car logx-events))
                     (msg (plist-get event :msg))
                     (data (plist-get event :data))
                     (expected-msg-query (concat (substring huge-raw 0 77) "..."))
                     (expected-data-query (concat (substring huge-raw 0 253) "...")))
                (should (string-search (concat "query:" expected-msg-query ")") msg))
                (should (= 256 (length (plist-get data :query))))
                (should (equal expected-data-query (plist-get data :query)))))))
      (delete-directory directory t))))

(ert-deftest denote-web-routes-note-e2e-suppresses-webx-info-and-runs-hook ()
  (let* ((directory (make-temp-file "denote-web-note-e2e-" t))
         (path (expand-file-name "20261227T120000--e2e.org" directory))
         (denote-web-index--ids (make-hash-table :test #'equal))
         (note (list :id "20261227T120000" :title "E2E" :sequence "7a"
                     :path path :tags '("notes")))
         (logx-events nil)
         (hook-events nil)
         (webx-server-log-enabled t)
         (webx-server-log-completed t)
         (webx-server-request-hook
          (list (lambda (ev) (push ev hook-events)))))
    (unwind-protect
        (progn
          (write-region "#+title: E2E\nbody\n" nil path nil 'silent)
          (setf (map-elt denote-web-index--ids "20261227T120000") note)
          (cl-letf (((symbol-function 'logx--level-enabled-p)
                     (lambda (_level _cat) t))
                    ((symbol-function 'logx--emit-event)
                     (lambda (level cat msg _src data)
                       (push (list :level level :cat cat :msg msg :data data)
                             logx-events)))
                    ((symbol-function 'denote-web-render-backlinks) #'ignore)
                    ((symbol-function 'denote-web-render-breadcrumbs) #'ignore)
                    ((symbol-function 'denote-web-render-series) #'ignore)
                    ((symbol-function 'denote-web-render-frontmatter) #'ignore)
                    ((symbol-function 'denote-web-render-note)
                     (lambda (_id _prefix) "<p>e2e</p>")))
            (let* ((req (webx-request-create
                         :method 'GET
                         :path "/api/notes/20261227T120000"
                         :prefix "/denote"
                         :params '(("id" . "20261227T120000"))
                         :state (list :request-id "req-e2e-1"
                                      :route "/api/notes/:id"
                                      :request-start (- (float-time) 0.01))))
                   (resp (denote-web-routes-note req)))
              (webx-server--finish-telemetry req resp)
              (should (= 200 (webx-response-status resp)))
              (should (eq t (plist-get (webx-request-state req) :suppress-log)))
              ;; Only denote-web's INFO log is emitted; webx's completion log is suppressed.
              (should (= 1 (length logx-events)))
              (let ((event (car logx-events)))
                (should (eq 'info (plist-get event :level)))
                (should (eq 'denote-web (plist-get event :cat)))
                (should (string-prefix-p "Served note 20261227T120000 ("
                                         (plist-get event :msg))))
              ;; webx-server-request-hook still runs.
              (should (= 1 (length hook-events)))
              (let ((hev (car hook-events)))
                (should (equal "req-e2e-1" (plist-get hev :request-id)))
                (should (= 200 (plist-get hev :status)))
                (should (equal "ok" (plist-get hev :outcome)))
                (should (equal "/denote" (plist-get hev :prefix)))
                (should (equal "/api/notes/:id" (plist-get hev :route)))
                (should (numberp (plist-get hev :duration-ms)))))))
      (delete-directory directory t))))

(ert-deftest denote-web-routes-word-count-and-created-time ()
  (should (= 0 (denote-web-routes--word-count "")))
  (should (= 0 (denote-web-routes--word-count nil)))
  (should (= 4 (denote-web-routes--word-count
                "<p>Hello&nbsp;world</p><script>ignore me</script><p>Two <em>more</em></p>")))
  (should (= 2 (denote-web-routes--word-count
                "<p data-attr=\"a > b\">One two</p>")))
  (should (denote-web-routes--note-created-time "20261226T090000"))
  (should-not (denote-web-routes--note-created-time "not-a-timestamp")))

(ert-deftest denote-web-ui-col-toggle-uses-control-radius ()
  (let ((css (webx-css-render (denote-web-ui-styles))))
    (should (string-match-p
             "\\.denote-col-toggle{[^}]*border-radius:var(--radius-control, 6px)"
             css))
    (should-not (string-match-p
                 "\\.denote-col-toggle{[^}]*border-radius:999px"
                 css))))

(ert-deftest denote-web-ui-ux-notes-css ()
  (let ((css (webx-css-render (denote-web-ui-styles))))
    (should (string-match-p
             "::-webkit-scrollbar-button{display:none;width:0;height:0;?}"
             css))
    (should-not (string-match-p
                 "\\.denote-tree-breadcrumbs"
                 css))
    (should-not (string-match-p
                 "#denote-breadcrumbs"
                 css))
    (should (string-match-p
             "\\.denote-tree-reset{"
             css))
    (should (string-match-p
             "\\.denote-reader-crumbs{[^}]*flex-wrap:wrap"
             css))
    (should-not (string-match-p
                 "\\.denote-reader-crumbs{[^}]*overflow-x:auto"
                 css))
    (should (string-match-p
             "\\.denote-reader-crumbs a{[^}]*text-overflow:ellipsis"
             css))
    (should (string-match-p
             "\\.denote-unlinked-ref{[^}]*underline dotted"
             css))))

(ert-deftest denote-web-routes-default-off-silos-and-journal ()
  (let* ((primary (make-temp-file "dw-routes-off-primary-" t))
         (secondary (make-temp-file "dw-routes-off-secondary-" t))
         (denote-directory primary)
         (denote-web-enable-silos nil)
         (denote-web-silo-directories (list secondary))
         (denote-web-enable-journal nil)
         (denote-web-include-journal nil)
         (denote-web-allow-mutations nil)
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-index--sequences (make-hash-table :test #'equal))
         (denote-web-index--silo-sequences (make-hash-table :test #'equal))
         (denote-web-index--paths (make-hash-table :test #'equal)))
    (unwind-protect
        (progn
          (setf (map-elt denote-web-index--ids "20261226T090000")
                (list :id "20261226T090000" :title "Ordinary" :sequence ""
                      :path (expand-file-name "20261226T090000--ordinary__journal.org" primary)
                      :tags '("journal") :silo "default" :is-journal t
                      :journal-date "2026-12-26"))
          ;; /api/silos returns only default silo when silos disabled.
          (let* ((resp (webx-dispatch
                        (denote-web-routes)
                        (webx-request-create :method 'GET :path "/api/silos")))
                 (json (json-parse-string (webx-response-body resp))))
            (should (= 200 (webx-response-status resp)))
            (should (eq :false (map-elt json "enableSilos")))
            (should (= 1 (length (map-elt json "silos"))))
            (let ((entry (aref (map-elt json "silos") 0)))
              (should (equal "default" (map-elt entry "id")))
              (should (eq t (map-elt entry "default")))
              (should (eq t (map-elt entry "available")))
              (should (= 1 (map-elt entry "noteCount")))
              (should (= 0 (map-elt entry "journalCount")))))
          ;; Journal and secondary silo routes return 404 when disabled.
          (dolist (path '("/api/journal" "/journal" "/journal/browse"
                          "/s/other/" "/s/other/tree/7a" "/s/other/journal"
                          "/s/other/browse" "/s/other/journal/browse"
                          "/s/other/tags" "/s/other/tags/work"))
            (should (= 404 (webx-response-status
                            (webx-dispatch
                             (denote-web-routes)
                             (webx-request-create :method 'GET :path path))))))
          ;; POST /api/journal returns 403 when mutations disabled.
          (should (= 403 (webx-response-status
                          (webx-dispatch
                           (denote-web-routes)
                           (webx-request-create :method 'POST :path "/api/journal")))))
          ;; POST /api/journal returns 404 when mutations enabled but journal disabled.
          (let ((denote-web-allow-mutations t))
            (should (= 404 (webx-response-status
                            (webx-dispatch
                             (denote-web-routes)
                             (webx-request-create :method 'POST :path "/api/journal"))))))
          ;; /api/index.json leaves note as ordinary and flags false when disabled.
          (let* ((resp (denote-web-routes-index
                        (webx-request-create :method 'GET :path "/api/index.json")))
                 (json (json-parse-string (webx-response-body resp)))
                 (note (aref (map-elt json "notes") 0)))
            (should (= 200 (webx-response-status resp)))
            (should (equal "default" (map-elt json "silo")))
            (should (eq :false (map-elt json "enableSilos")))
            (should (eq :false (map-elt json "enableJournal")))
            (should (eq :false (map-elt json "includeJournal")))
            (should (eq :null (map-elt json "journal")))
            (should (= 1 (length (map-elt json "notes"))))
            (should (equal "default" (map-elt note "silo")))
            (should (eq :false (map-elt note "isJournal")))
            (should (eq :null (map-elt note "journalDate"))))
          ;; Shell omits silo switcher, Journal button, and Include journal checkbox.
          (let ((html (webx-response-body
                       (denote-web-routes-shell
                        (webx-request-create :prefix "/denote")))))
            (should (string-search "data-silo=\"default\"" html))
            (should (string-search "data-enable-silos=\"false\"" html))
            (should (string-search "data-enable-journal=\"false\"" html))
            (should (string-search "data-include-journal=\"false\"" html))
            (should-not (string-search "id=\"denote-silo-select\"" html))
            (should-not (string-search "id=\"denote-toggle-journal\"" html))
            (should-not (string-search "id=\"denote-include-journal\"" html))
            (should-not (string-search "id=\"denote-journal\"" html))))
      (delete-directory primary t)
      (delete-directory secondary t))))

(ert-deftest denote-web-routes-silos-and-journal-enabled ()
  (let* ((root (make-temp-file "dw-routes-on-" t))
         (primary (expand-file-name "primary/" root))
         (work (expand-file-name "work/" root))
         (missing (expand-file-name "missing/" root))
         (jdir (expand-file-name "journal/" primary))
         (denote-directory primary)
         (denote-web-enable-silos t)
         (denote-web-silo-directories (list work missing))
         (denote-web-silo-include-missing nil)
         (denote-web-enable-journal t)
         (denote-web-include-journal nil)
         (denote-web-journal-directory nil)
         (denote-web-journal-keywords nil)
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-index--sequences (make-hash-table :test #'equal))
         (denote-web-index--silo-sequences (make-hash-table :test #'equal))
         (denote-web-index--paths (make-hash-table :test #'equal)))
    (unwind-protect
        (progn
          (make-directory jdir t)
          (make-directory work t)
          (write-region "#+title: Primary Note\nprimary body\n" nil
                        (expand-file-name "20260701T100000==7a--primary-note__notes.org" primary)
                        nil 'silent)
          (write-region "#+title: July Entry\njournal one\n" nil
                        (expand-file-name "20260702T090000--july-entry__journal.org" jdir)
                        nil 'silent)
          (write-region "#+title: Aug Entry\njournal two\n" nil
                        (expand-file-name "20260803T090000--aug-entry__journal.org" jdir)
                        nil 'silent)
          (write-region "#+title: Work Note\nwork body\n" nil
                        (expand-file-name "20260704T100000==7a--work-note__work.org" work)
                        nil 'silent)
          (denote-web-index-build)
          ;; /api/silos lists default, work, and unavailable missing silo.
          (let* ((resp (webx-dispatch
                        (denote-web-routes)
                        (webx-request-create :method 'GET :path "/api/silos")))
                 (json (json-parse-string (webx-response-body resp)))
                 (silos (map-elt json "silos")))
            (should (= 200 (webx-response-status resp)))
            (should (eq t (map-elt json "enableSilos")))
            (should (= 3 (length silos)))
            (should (= 3 (map-elt (aref silos 0) "noteCount")))
            (should (= 2 (map-elt (aref silos 0) "journalCount")))
            (should (equal "work" (map-elt (aref silos 1) "id")))
            (should (= 1 (map-elt (aref silos 1) "noteCount")))
            (should (equal "missing" (map-elt (aref silos 2) "id")))
            (should (eq :false (map-elt (aref silos 2) "available"))))
          ;; Unavailable silo returns 404 on /s/:silo/ and /api/index.json?silo=.
          (should (= 404 (webx-response-status
                          (webx-dispatch
                           (denote-web-routes)
                           (webx-request-create :method 'GET :path "/s/missing/")))))
          (should (= 404 (webx-response-status
                          (denote-web-routes-index
                           (webx-request-create :method 'GET
                                                :query '(("silo" . "missing")))))))
          ;; /api/index.json excludes unsequenced journal notes by default.
          (let* ((resp (denote-web-routes-index
                        (webx-request-create :method 'GET :path "/api/index.json")))
                 (json (json-parse-string (webx-response-body resp))))
            (should (= 200 (webx-response-status resp)))
            (should (eq t (map-elt json "enableSilos")))
            (should (eq :false (map-elt json "includeMissingSilos")))
            (should (eq t (map-elt json "enableJournal")))
            (should (eq :false (map-elt json "includeJournal")))
            (should (= 1 (length (map-elt json "notes"))))
            (should (= 2 (map-elt (map-elt json "journal") "count"))))
          ;; ?includeJournal=true includes unsequenced journal notes.
          (let* ((resp (denote-web-routes-index
                        (webx-request-create :method 'GET
                                             :query '(("includeJournal" . "true")))))
                 (json (json-parse-string (webx-response-body resp))))
            (should (eq t (map-elt json "includeJournal")))
            (should (= 3 (length (map-elt json "notes")))))
          ;; ?silo=work scopes /api/index.json to work silo.
          (let* ((resp (denote-web-routes-index
                        (webx-request-create :method 'GET
                                             :query '(("silo" . "work")))))
                 (json (json-parse-string (webx-response-body resp)))
                 (note (aref (map-elt json "notes") 0)))
            (should (equal "work" (map-elt json "silo")))
            (should (= 1 (length (map-elt json "notes"))))
            (should (equal "work" (map-elt note "silo"))))
          ;; /api/journal returns timeline, months, and calendar day counts.
          (let* ((resp (webx-dispatch
                        (denote-web-routes)
                        (webx-request-create :method 'GET :path "/api/journal"
                                             :query '(("year" . "2026") ("month" . "7")))))
                 (json (json-parse-string (webx-response-body resp)))
                 (cal (map-elt json "calendar"))
                 (days (map-elt cal "days")))
            (should (= 200 (webx-response-status resp)))
            (should (equal "default" (map-elt json "silo")))
            (should (eq t (map-elt json "available")))
            (should (= 2 (map-elt json "count")))
            (should (= 2026 (map-elt json "year")))
            (should (= 7 (map-elt json "month")))
            (should (= 1 (map-elt days "2")))
            (should (= 2 (length (map-elt json "months"))))
            (should (= 1 (length (map-elt json "groups")))))
          ;; Invalid month on /api/journal returns 400.
          (should (= 400 (webx-response-status
                          (webx-dispatch
                           (denote-web-routes)
                           (webx-request-create :method 'GET :path "/api/journal"
                                                :query '(("month" . "13")))))))
          ;; Canonical /api/notes/:id resolves across silos and enriches journal prev/next.
          (let* ((resp (webx-dispatch
                        (denote-web-routes)
                        (webx-request-create :method 'GET :path "/api/notes/20260702T090000")))
                 (json (json-parse-string (webx-response-body resp)))
                 (journal (map-elt json "journal")))
            (should (= 200 (webx-response-status resp)))
            (should (equal "2026-07-02" (map-elt journal "date")))
            (should (eq :null (map-elt journal "prev")))
            (should (equal "20260803T090000" (map-elt (map-elt journal "next") "id"))))
          (let* ((resp (webx-dispatch
                        (denote-web-routes)
                        (webx-request-create :method 'GET :path "/api/notes/20260704T100000")))
                 (json (json-parse-string (webx-response-body resp))))
            (should (= 200 (webx-response-status resp)))
            (should (equal "work" (map-elt (map-elt json "note") "silo")))
            (should-not (map-elt json "journal")))
          ;; Shell renders switcher, Journal button, and unchecked Include journal.
          (let ((html (webx-response-body
                       (webx-dispatch
                        (denote-web-routes)
                        (webx-request-create :method 'GET :path "/s/work/"
                                             :prefix "/denote")))))
            (should (string-search "data-silo=\"work\"" html))
            (should (string-search "data-enable-silos=\"true\"" html))
            (should (string-search "data-include-missing-silos=\"false\"" html))
            (should (string-search "data-enable-journal=\"true\"" html))
            (should (string-search "id=\"denote-silo-select\"" html))
            (should (string-search "value=\"work\" selected" html))
            (should-not (string-search "value=\"missing\"" html))
            (should (string-search "id=\"denote-toggle-journal\"" html))
            (should (string-search "id=\"denote-include-journal\"" html))
            (should-not (string-match-p
                         "id=\"denote-include-journal\"[^>]*checked=" html)))
          ;; With denote-web-silo-include-missing t, both /api/index.json and
          ;; SSR shell expose the flag and include the disabled missing option.
          (let ((denote-web-silo-include-missing t))
            (let* ((resp (denote-web-routes-index
                          (webx-request-create :method 'GET :path "/api/index.json")))
                   (json (json-parse-string (webx-response-body resp))))
              (should (eq t (map-elt json "includeMissingSilos")))
              (should (= 3 (length (map-elt json "silos")))))
            (let ((html (webx-response-body
                         (webx-dispatch
                          (denote-web-routes)
                          (webx-request-create :method 'GET :path "/s/work/"
                                               :prefix "/denote")))))
              (should (string-search "data-include-missing-silos=\"true\"" html))
              (should (string-search "value=\"missing\" disabled" html))))
          ;; /journal and /s/work/journal activate journal tab.
          (let ((html (webx-response-body
                       (webx-dispatch
                        (denote-web-routes)
                        (webx-request-create :method 'GET :path "/journal"
                                             :prefix "/denote")))))
            (should (string-search "data-tab=\"journal\"" html)))
          ;; Canonical /n/:id in work silo sets data-silo="work".
          (let ((html (webx-response-body
                       (webx-dispatch
                        (denote-web-routes)
                        (webx-request-create :method 'GET :path "/n/20260704T100000"
                                             :prefix "/denote")))))
            (should (string-search "data-silo=\"work\"" html))
            (should (string-search "data-tab=\"reader\"" html))))
      (delete-directory root t))))

(ert-deftest denote-web-routes-search-scopes-silo-and-external-journal ()
  (skip-unless (executable-find "rg"))
  (let* ((root (make-temp-file "dw-routes-search-" t))
         (primary (expand-file-name "primary/" root))
         (work (expand-file-name "work/" root))
         (ext-journal (expand-file-name "ext-journal/" root))
         (denote-directory primary)
         (denote-web-enable-silos t)
         (denote-web-silo-directories (list work))
         (denote-web-enable-journal t)
         (denote-web-journal-directory ext-journal)
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-index--sequences (make-hash-table :test #'equal))
         (denote-web-index--silo-sequences (make-hash-table :test #'equal))
         (denote-web-index--paths (make-hash-table :test #'equal)))
    (unwind-protect
        (progn
          (make-directory primary t)
          (make-directory work t)
          (make-directory ext-journal t)
          (write-region "shared-needle in primary\n" nil
                        (expand-file-name "20260701T100000--p.org" primary) nil 'silent)
          (write-region "shared-needle in work\n" nil
                        (expand-file-name "20260702T100000--w.org" work) nil 'silent)
          (write-region "shared-needle in journal\n" nil
                        (expand-file-name "20260703T100000--j__journal.org" ext-journal)
                        nil 'silent)
          (denote-web-index-build)
          ;; Default silo includes external journal dir but not work silo.
          (let ((result nil)
                (req (webx-request-create :query '(("q" . "shared-needle")))))
            (setf (webx-request-state req)
                  (list :webx-respond (lambda (_req resp) (setq result resp))))
            (should (eq :async (denote-web-routes-search req)))
            (let ((deadline (+ (float-time) 5)))
              (while (and (not result) (< (float-time) deadline))
                (accept-process-output nil 0.05)))
            (should result)
            (let* ((json (json-parse-string (webx-response-body result)))
                   (ids (append (map-elt json "ids") nil)))
              (should (equal "default" (map-elt json "silo")))
              (should (member "20260701T100000" ids))
              (should (member "20260703T100000" ids))
              (should-not (member "20260702T100000" ids))))
          ;; ?silo=work searches only work silo.
          (let ((result nil)
                (req (webx-request-create :query '(("q" . "shared-needle") ("silo" . "work")))))
            (setf (webx-request-state req)
                  (list :webx-respond (lambda (_req resp) (setq result resp))))
            (should (eq :async (denote-web-routes-search req)))
            (let ((deadline (+ (float-time) 5)))
              (while (and (not result) (< (float-time) deadline))
                (accept-process-output nil 0.05)))
            (should result)
            (let* ((json (json-parse-string (webx-response-body result)))
                   (ids (append (map-elt json "ids") nil)))
              (should (equal "work" (map-elt json "silo")))
              (should (equal '("20260702T100000") ids)))))
      (delete-directory root t))))

(ert-deftest denote-web-routes-index-updated-broadcasts-silo ()
  (let ((events nil))
    (cl-letf (((symbol-function 'webx-apps-ws-hub) (lambda () 'hub))
              ((symbol-function 'webx-ws-broadcast)
               (lambda (_hub event payload)
                 (push (cons event payload) events))))
      (denote-web-routes-index-updated
       '((:id "1" :path "/a.org" :silo "default" :title "A"))
       '((:id "1" :path "/a.org" :silo "default" :title "A")
         (:id "2" :path "/b.org" :silo "work" :title "B")))
      (let ((payload (cdr (assoc "index-updated" events))))
        (should payload)
        (should (= 2 (plist-get payload :count)))
        (should (equal "work" (plist-get payload :silo)))
        (should (equal ["work"] (plist-get payload :silos)))))))

(provide 'test-denote-web-routes)
;;; test-denote-web-routes.el ends here
