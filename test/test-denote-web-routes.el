;;; test-denote-web-routes.el --- Mounted route tests -*- lexical-binding: t; -*-
;;; Commentary:
;; Temporary files and a private registry isolate application state.
;;; Code:
(require 'ert)
(require 'denote-web)
(require 'webx-server)

(ert-deftest denote-web-routes-canonical-json-and-missing-note ()
  (let ((denote-web-index--ids (make-hash-table :test #'equal))
        (denote-web-index--sequences (make-hash-table :test #'equal)))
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
                    (denote-web-routes-search (webx-request-create)))))))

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
  (let ((denote-web-index--ids (make-hash-table :test #'equal))
        (denote-web-display-persistence 'both))
    (let* ((resp (denote-web-routes-shell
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
      (should-not (string-search "id=\"denote-search\"" html)))))

(ert-deftest denote-web-routes-shell-configurable-width ()
  (let ((denote-web-index--ids (make-hash-table :test #'equal))
        (denote-web-full-width nil)
        (denote-web-content-max-width "78ch"))
    (let* ((resp (denote-web-routes-shell
                  (webx-request-create :prefix "/denote")))
           (html (webx-response-body resp)))
      (should (string-search "data-full-width=\"false\"" html))
      (should (string-search "<main class=\"webx-main\">" html))
      (should-not (string-search "<main class=\"webx-main webx-main--full-bleed\"" html))
      (should (string-search "--denote-reader-max-width:78ch" html)))))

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
    (should (string-match-p
             "\\.denote-tree-breadcrumbs{[^}]*flex-wrap:wrap"
             css))
    (should-not (string-match-p
                 "\\.denote-tree-breadcrumbs{[^}]*overflow-x:auto"
                 css))
    (should (string-match-p
             "\\.denote-tree-crumb-title{[^}]*text-overflow:ellipsis"
             css))
    (should (string-match-p
             "\\.denote-unlinked-ref{[^}]*underline dotted"
             css))))

(provide 'test-denote-web-routes)
;;; test-denote-web-routes.el ends here
