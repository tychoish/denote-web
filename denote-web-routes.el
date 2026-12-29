;;; denote-web-routes.el --- Denote HTTP and search handlers -*- lexical-binding: t; -*-
;;; Commentary:
;; HTTP handlers for mounting in the shared webx host.
;;; Code:
(require 'denote-web-render)
(require 'denote-web-text)
(require 'webx-apps)
(require 'webx-dom)
(require 'webx-view)
(require 'denote-web-ui)
(require 'dom)
(require 'denote-web-sync)
(require 'denote-web-mutate)
(require 'logx)
(defvar denote-web-allow-mutations)
(defvar denote-web-allow-repo-sync)
(defvar denote-web-include-unsequenced t)
(declare-function webx-request-duration-ms "webx" (request))
(declare-function webx-request-suppress-log "webx" (request))

(defcustom denote-web-display-persistence 'both
  "Storage backend for header display controls mode.
Supports `cookie' (zero-FOUC initial HTML paint), `local-storage',
or `both'."
  :type '(choice (const :tag "Cookie and localStorage" both)
                 (const :tag "Cookie only" cookie)
                 (const :tag "localStorage only" local-storage))
  :group 'denote-web)

(defcustom denote-web-tree-initial-state 'collapsed
  "Default expansion state for sidebar tree branches with no saved state.
`collapsed' starts with only top-level nodes visible until expanded.
`expanded' opens every branch on first visit."
  :type '(choice (const :tag "Collapsed" collapsed)
                 (const :tag "Expanded" expanded))
  :group 'denote-web)

(defun denote-web-routes--cookie-value (request name)
  "Return cookie NAME from REQUEST's Cookie header, or nil."
  (when-let* ((header (and request (webx-request-header request "Cookie")))
              (parts (split-string header ";" t "[ \t]+")))
    (seq-some (lambda (part)
                (when-let* ((pos (string-search "=" part))
                            ((string= (substring part 0 pos) name)))
                  (substring part (1+ pos))))
              parts)))

(defun denote-web-routes--controls-display (request)
  "Return initial `data-controls-display' value for REQUEST."
  (let ((raw (when (memq denote-web-display-persistence '(cookie both))
               (denote-web-routes--cookie-value request "denote-controls-display"))))
    (if (member raw '("icons" "labels" "both")) raw "both")))

(defun denote-web-routes--find-by-filename (filename)
  "Look up an indexed note strictly matching exact basename FILENAME.
Rejects traversal segments and path separators."
  (when (and (stringp filename)
             (not (string-empty-p filename))
             (not (string-match-p "[/\\\\]" filename))
             (not (string-search ".." filename)))
    (seq-find (lambda (note)
                (when-let* ((path (plist-get note :path)))
                  (equal filename (file-name-nondirectory path))))
              (map-values denote-web-index--ids))))

(defun denote-web-routes-source (request)
  "Serve raw source text for indexed filename in REQUEST as text/plain."
  (let* ((filename (webx-request-param request "filename"))
         (req-id (plist-get (webx-request-state request) :request-id))
         (note (denote-web-routes--find-by-filename filename))
         (path (and note (plist-get note :path))))
    (if (and path (file-readable-p path))
        (progn
          (logx-info :cat 'denote-web :msg "Served raw source"
                     :request-id req-id :filename filename :status 200)
          (webx-response-create
           :status 200
           :headers '(("Content-Type" . "text/plain; charset=utf-8")
                      ("X-Content-Type-Options" . "nosniff"))
           :file path))
      (logx-warn :cat 'denote-web :msg "Source note not found"
                 :request-id req-id :filename filename :status 404)
      (webx-error 404 "Unknown note source"))))

(defun denote-web-routes--public-note (note)
  "Convert indexed NOTE to a JSON-safe public representation."
  (list :id (plist-get note :id) :title (plist-get note :title)
        :sequence (or (plist-get note :sequence) "")
        :filename (file-name-nondirectory (or (plist-get note :path) ""))
        :directory (file-name-directory (or (plist-get note :path) ""))
        :modified (when-let* ((time (car (plist-get note :mtime))))
                    (format-time-string "%Y-%m-%d %H:%M" time))
        :tags (vconcat (plist-get note :tags))))

(defvar denote-dash-saved-views)
(declare-function denote-dash-view-name "denote-dash" (view))
(declare-function denote-dash-view-filter "denote-dash" (view))
(declare-function denote-dash-view-narrowed-sequences "denote-dash" (view))

(defun denote-web-routes--filter-text (expression)
  "Represent saved filter EXPRESSION in browser filter syntax."
  (cond
   ((null expression) "")
   ((stringp expression)
    (if (or (string-prefix-p "+" expression) (string-prefix-p "-" expression)
            (string-prefix-p "seq:" expression))
        expression
      (concat "+" expression)))
   ((symbolp expression) (symbol-name expression))
   ((listp expression)
    (concat "(" (symbol-name (car expression)) " "
            (mapconcat #'denote-web-routes--filter-text (cdr expression) " ") ")"))
   (t (user-error "Unsupported saved filter: %S" expression))))

(defun denote-web-routes--saved-views ()
  "Return optional denote-dash saved filters without loading that package."
  (when (and (featurep 'denote-dash) (fboundp 'denote-dash-view-filter))
    (seq-map
     (lambda (view)
       (list :name (denote-dash-view-name view)
             :filter (denote-web-routes--filter-text (denote-dash-view-filter view))
             :prefix (or (car (denote-dash-view-narrowed-sequences view)) "")))
     denote-dash-saved-views)))

(defun denote-web-routes-index (_request)
  "Return the warm index for REQUEST without rescanning disk."
  (let ((notes (if denote-web-include-unsequenced
                   (map-values denote-web-index--ids)
                 (seq-filter (lambda (note)
                               (not (string-empty-p (or (plist-get note :sequence) ""))))
                             (map-values denote-web-index--ids)))))
    (webx-json (list :tags (vconcat (delete-dups (seq-mapcat (lambda (note) (copy-sequence (plist-get note :tags)))
                                                             notes)))
                     :views (vconcat (denote-web-routes--saved-views))
                     :mutations (if denote-web-allow-mutations t :false)
                     :repoSync (if denote-web-allow-repo-sync t :false)
                     :includeUnsequenced (if denote-web-include-unsequenced t :false)
                     :notes (vconcat (seq-map #'denote-web-routes--public-note notes))))))

(defconst denote-web-routes--query-msg-max 80
  "Maximum length of query string included in log summary messages.")

(defconst denote-web-routes--query-data-max 256
  "Maximum length of query string included in structured log data.")

(defun denote-web-routes--truncate-string (str max-len)
  "Truncate STR to at most MAX-LEN characters, appending \"...\" if clipped."
  (if (and (stringp str) (> (length str) max-len))
      (concat (substring str 0 (max 0 (- max-len 3))) "...")
    str))

(defun denote-web-routes--request-duration-ms (request)
  "Return elapsed duration in milliseconds for REQUEST, or nil."
  (when (fboundp 'webx-request-duration-ms)
    (webx-request-duration-ms request)))

(defun denote-web-routes--utf8-bytes (text)
  "Return the UTF-8 byte length of TEXT."
  (let ((str (or text "")))
    (string-bytes
     (if (multibyte-string-p str)
         (encode-coding-string str 'utf-8)
       str))))

(defun denote-web-routes-note (request)
  "Return rendered content for the ID in REQUEST."
  (let* ((id (webx-request-param request "id"))
         (req-id (plist-get (webx-request-state request) :request-id))
         (prefix (webx-request-prefix request))
         (query (webx-request-query request)))
    (if-let* ((note (denote-web-index-get id)))
        (let* ((backlinks (denote-web-render-backlinks id))
               (breadcrumbs (denote-web-render-breadcrumbs id))
               (series (denote-web-render-series id))
               (frontmatter (denote-web-render-frontmatter id))
               (html (denote-web-render-note id prefix))
               (resp (webx-json
                      (list :note (denote-web-routes--public-note note)
                            :backlinks (vconcat (seq-map #'denote-web-routes--public-note backlinks))
                            :breadcrumbs (vconcat (seq-map #'denote-web-routes--public-note breadcrumbs))
                            :series (vconcat (seq-map #'denote-web-routes--public-note series))
                            :frontmatter frontmatter
                            :html html)))
               (dur-ms (denote-web-routes--request-duration-ms request))
               (payload-bytes (denote-web-routes--utf8-bytes (webx-response-body resp)))
               (html-bytes (denote-web-routes--utf8-bytes html))
               (backlink-count (length backlinks))
               (breadcrumb-count (length breadcrumbs))
               (series-count (length series))
               (query-raw (when query
                            (mapconcat (lambda (pair)
                                         (format "%s=%s" (car pair) (cdr pair)))
                                       query "&")))
               (query-msg (denote-web-routes--truncate-string
                           query-raw denote-web-routes--query-msg-max))
               (query-data (denote-web-routes--truncate-string
                            query-raw denote-web-routes--query-data-max))
               (details (delq nil
                              (list (when (numberp dur-ms) (format "dur:%.2fms" dur-ms))
                                    (format "size:%dB" payload-bytes)
                                    (format "html:%dB" html-bytes)
                                    (format "backlinks:%d" backlink-count)
                                    (format "series:%d" series-count)
                                    (when (and (stringp prefix) (not (string-empty-p prefix)))
                                      (format "prefix:%s" prefix))
                                    (when denote-web-allow-mutations "mutations:true")
                                    (when denote-web-allow-repo-sync "repo_sync:true")
                                    (unless denote-web-include-unsequenced "unsequenced:false")
                                    (when query-msg (format "query:%s" query-msg)))))
               (msg (format "Served note %s (%s)" id (mapconcat #'identity details " "))))
          (when (fboundp 'webx-request-suppress-log)
            (webx-request-suppress-log request))
          (logx-info :cat 'denote-web :msg msg
                     :request-id req-id :note-id id :status 200
                     :prefix prefix
                     :duration_ms dur-ms
                     :payload_bytes payload-bytes
                     :html_bytes html-bytes
                     :backlinks backlink-count
                     :breadcrumbs breadcrumb-count
                     :series series-count
                     :mutations (if denote-web-allow-mutations t :false)
                     :repo_sync (if denote-web-allow-repo-sync t :false)
                     :include_unsequenced (if denote-web-include-unsequenced t :false)
                     :query query-data)
          resp)
      (let* ((dur-ms (denote-web-routes--request-duration-ms request))
             (msg (if (numberp dur-ms)
                      (format "Note not found %s (dur:%.2fms)" id dur-ms)
                    (format "Note not found %s" id))))
        (logx-warn :cat 'denote-web :msg msg
                   :request-id req-id :note-id id :status 404
                   :prefix prefix :duration_ms dur-ms))
      (webx-error 404 "Unknown note"))))

(defun denote-web-routes-redirect (request)
  "Redirect sequence or filename in REQUEST to its canonical note URL."
  (condition-case err
      (if-let* ((id (denote-web-render-resolve-target
                     (or (webx-request-param request "seq")
                         (webx-request-param request "filename")))))
          (webx-redirect (concat (webx-request-prefix request) "/n/" id))
        (webx-error 404 "Unknown note"))
    (user-error (webx-error 409 (error-message-string err)))))

(defun denote-web-routes-shell (request)
  "Render the responsive Denote shell for REQUEST."
  (let* ((prefix (webx-request-prefix request))
         (id (webx-request-param request "id"))
         (scope (or (webx-request-param request "seq")
                    (webx-request-query-param request "prefix") ""))
         (controls-display (denote-web-routes--controls-display request))
         (display-persistence (symbol-name denote-web-display-persistence)))
    (if (and id (not (denote-web-index-get id)))
        (webx-error 404 "Unknown note")
      (webx-html
       (webx-dom-render
        (webx-dom-page
         :title "Denote"
         :head-extra (denote-web-ui-font-head)
         :header nil
         :scripts (list (concat prefix "/static/denote-app.mjs"))
         :body
         `(div ((id . "denote-app") (data-prefix . ,prefix) (data-scope . ,scope)
                (data-note-id . ,(or id "")) (data-tab . ,(if id "reader" "tree"))
                (data-library-collapsed . "true")
                (data-controls-display . ,controls-display)
                (data-display-persistence . ,display-persistence)
                (data-tree-initial . ,(symbol-name denote-web-tree-initial-state))
                (data-show-series . ,(symbol-name denote-web-show-series)))
               (noscript nil
                         (p nil (a ((href . ,(concat prefix "/browse")))
                                   "Browse the plain note index")))
               (header ((class . "denote-header"))
                       (a ((class . "denote-brand") (href . ,(concat prefix "/"))
                           (title . "Denote home"))
                          (span ((class . "denote-logo-mark") (aria-hidden . "true")) "d.")
                          (span ((class . "denote-wordmark")) "Denote"))
                       (div ((class . "denote-header-controls"))
                            (div ((class . "denote-sidebar-controls"))
                                 (button ((id . "denote-toggle-library") (type . "button")
                                          (aria-expanded . "false") (aria-controls . "denote-library")
                                          (aria-label . "Filter") (title . "Open filters"))
                                         (span ((class . "denote-icon") (aria-hidden . "true")) "◧")
                                         (span ((class . "denote-btn-label")) "Filter"))
                                 (button ((id . "denote-toggle-table") (type . "button")
                                          (aria-pressed . "false") (aria-controls . "denote-table")
                                          (aria-label . "Table") (title . "Toggle table view"))
                                         (span ((class . "denote-icon") (aria-hidden . "true")) "▤")
                                         (span ((class . "denote-btn-label")) "Table"))
                                 (button ((id . "denote-toggle-list") (type . "button")
                                          (aria-expanded . "true") (aria-controls . "denote-list-sidebar")
                                          (aria-label . "Tree") (title . "Toggle tree sidebar"))
                                         (span ((class . "denote-icon") (aria-hidden . "true")) "☰")
                                         (span ((class . "denote-btn-label")) "Tree")))
                            (a ((id . "denote-text-link") (class . "denote-header-link")
                                (href . ,(concat prefix "/browse"))
                                (aria-label . "Plain text index") (title . "Plain text index"))
                               (span ((class . "denote-icon") (aria-hidden . "true")) "¶")
                               (span ((class . "denote-btn-label")) "Text"))
                            (button ((id . "denote-command-trigger") (type . "button")
                                     (aria-label . "Find a note") (title . "Find a note (Ctrl / ⌘ K)"))
                                    (span ((class . "denote-icon") (aria-hidden . "true")) "⌕")
                                    (span ((class . "denote-btn-label")) "Find")
                                    (kbd ((class . "denote-keyboard-hint")) "⌘K"))
                            (details ((id . "denote-theme") (class . "denote-display-menu"))
                                     (summary ((id . "denote-display-trigger") (class . "denote-display-trigger")
                                               (aria-label . "Display settings") (title . "Display settings"))
                                              (span ((class . "denote-icon") (aria-hidden . "true")) "◐")
                                              (span ((class . "denote-btn-label")) "Display"))
                                     (div ((class . "denote-display-popover") (role . "menu")
                                           (aria-label . "Display settings"))
                                          (div ((class . "denote-display-group") (role . "group")
                                                (aria-label . "Theme"))
                                               (span ((class . "denote-display-heading")) "Theme")
                                               (div ((class . "denote-display-options"))
                                                    (button ((id . "denote-theme-light") (type . "button")
                                                             (role . "menuitemradio")
                                                             (data-theme-choice . "light")
                                                             (aria-checked . "true")
                                                             (aria-pressed . "true")) "Light")
                                                    (button ((id . "denote-theme-dark") (type . "button")
                                                             (role . "menuitemradio")
                                                             (data-theme-choice . "dark")
                                                             (aria-checked . "false")
                                                             (aria-pressed . "false")) "Dark")))
                                          (div ((class . "denote-display-group") (role . "group")
                                                (aria-label . "Font"))
                                               (span ((class . "denote-display-heading")) "Font")
                                               (div ((class . "denote-display-options"))
                                                    (button ((id . "denote-font-serif") (type . "button")
                                                             (role . "menuitemradio")
                                                             (data-font-choice . "serif")
                                                             (aria-checked . "true")
                                                             (aria-pressed . "true")) "Serif")
                                                    (button ((id . "denote-font-sans") (type . "button")
                                                             (role . "menuitemradio")
                                                             (data-font-choice . "sans")
                                                             (aria-checked . "false")
                                                             (aria-pressed . "false")) "Sans")))
                                          (div ((class . "denote-display-group") (role . "group")
                                                (aria-label . "Controls"))
                                               (span ((class . "denote-display-heading")) "Controls")
                                               (div ((class . "denote-display-options denote-display-options--three"))
                                                    (button ((id . "denote-controls-icons") (type . "button")
                                                             (role . "menuitemradio")
                                                             (data-controls-choice . "icons")
                                                             (aria-checked . ,(if (string= controls-display "icons") "true" "false"))) "Icons")
                                                    (button ((id . "denote-controls-labels") (type . "button")
                                                             (role . "menuitemradio")
                                                             (data-controls-choice . "labels")
                                                             (aria-checked . ,(if (string= controls-display "labels") "true" "false"))) "Labels")
                                                    (button ((id . "denote-controls-both") (type . "button")
                                                             (role . "menuitemradio")
                                                             (data-controls-choice . "both")
                                                             (aria-checked . ,(if (string= controls-display "both") "true" "false"))) "Both")))))))
               (aside ((id . "denote-library") (class . "denote-toolbar")
                       (aria-label . "Filter notes"))
                      (h2 nil "Filter")
                      (label ((for . "denote-filter")) "Filter notes")
                      (input ((id . "denote-filter") (type . "search")
                              (value . ,(or (webx-request-query-param request "filter") ""))
                              (placeholder . "+tag, title, or seq:7a")))
                      (p ((class . "denote-filter-hint"))
                         "Syntax: +tag, -tag, seq:7a, or title text")
                      (form ((id . "denote-content-search") (class . "denote-content-search"))
                            (label ((for . "denote-content-query")) "Search note contents")
                            (div ((class . "denote-content-search-row"))
                                 (input ((id . "denote-content-query") (type . "search") (required . "required")
                                         (placeholder . "Full-text search…")))
                                 (button ((type . "submit")) "Search")))
                      (div ((id . "denote-results")) "")
                      (label ((for . "denote-view")) "Saved view")
                      (select ((id . "denote-view")) (option ((value . "")) "Choose a saved view"))
                      (label ((for . "denote-scope")) "Sequence prefix")
                      (input ((id . "denote-scope") (value . ,scope)))
                      (label ((for . "denote-depth")) "Depth · 0 shows all")
                      (input ((id . "denote-depth") (type . "number") (min . "0") (value . "0")))
                      (label ((class . "denote-checkbox"))
                             (input ((id . "denote-unsequenced") (type . "checkbox") (checked . "checked")))
                             "Include unsequenced")
                      (p ((id . "denote-status") (role . "status") (aria-live . "polite")) "Loading notes…")
                      (p ((id . "denote-cache-status") (role . "status")) "Connecting…")
                      (button ((id . "denote-refresh") (type . "button")) "Refresh metadata")
                      (nav ((id . "denote-breadcrumbs") (aria-label . "Sequence scope")) " ")
                      (div ((id . "denote-actions")) " "))
               (div ((class . "denote-layout"))
                    (aside ((id . "denote-list-sidebar"))
                           (nav ((class . "denote-tabs denote-mobile-tabs") (aria-label . "Views"))
                                ,@(seq-map (lambda (tab)
                                             `(button ((type . "button") (data-webx-tab . ,tab)) ,(capitalize tab)))
                                           '("tree" "reader")))
                           (section ((id . "denote-tree") (data-webx-panel . "tree") (aria-label . "Note hierarchy")) " "))
                    (div ((id . "denote-list-resizer") (class . "denote-resizer")
                          (role . "separator") (aria-orientation . "vertical")
                          (aria-label . "Resize tree sidebar")
                          (aria-valuemin . "260") (aria-valuemax . "600")
                          (aria-valuenow . "340") (tabindex . "0")) "")
                    (section ((id . "denote-table") (data-webx-panel . "table") (aria-label . "Note table")) " ")
                    (article ((id . "denote-reader") (data-webx-panel . "reader")) ""))
               ,(webx-command-menu
                 :id "denote-palette" :title "Find a note…"
                 :search-label "Search titles, sequences and tags"))
         :styles (list (denote-web-ui-styles))))))))

(defun denote-web-routes--search-command (query)
  "Choose an asynchronous literal search command for QUERY."
  (let ((root (car (denote-directories))))
    (cond
     ((executable-find "rg")
      (list :root root :command
            (append (list "rg" "--files-with-matches" "--null" "--fixed-strings" "--" query)
                    (denote-directories))))
     ((and (executable-find "git") (locate-dominating-file root ".git"))
      (let ((git-root (locate-dominating-file root ".git")))
        (list :root git-root :command
              (list "git" "grep" "--untracked" "-lFz" "-e" query "--" (file-relative-name root git-root)))))
     ((executable-find "grep")
      (list :root root :command
            (append (list "grep" "-rlFZ" "-e" query "--") (denote-directories))))
     (t nil))))

(defun denote-web-routes-search (request)
  "Search note contents asynchronously for literal query in REQUEST."
  (let ((query (webx-request-query-param request "q")))
    (cond
     ((or (null query) (string-empty-p query)) (webx-error 400 "Missing query"))
     ((not (denote-web-routes--search-command query)) (webx-error 503 "No content search backend"))
     (t
      (let* ((search (denote-web-routes--search-command query))
             (root (plist-get search :root))
            (buffer (generate-new-buffer " *denote-web-search*"))
            (default-directory root))
        (make-process
         :name "denote-web-search" :buffer buffer :noquery t
         :connection-type (quote pipe)
         :command (plist-get search :command)
         :sentinel
         (lambda (process _event)
           (when (memq (process-status process) '(exit signal))
             (unwind-protect
                 (with-current-buffer buffer
                   (webx-respond
                    request
                    (if (> (process-exit-status process) 1)
                        (webx-error 500 "Content search failed")
                      (webx-json
                       (list :ids
                             (vconcat
                              (delq nil
                                    (seq-map
                                     (lambda (path)
                                       (map-elt denote-web-index--paths
                                                (expand-file-name path root)))
                                     (split-string (buffer-string) "\0" t)))))))))
               (kill-buffer buffer))))))
      :async))))

(defun denote-web-routes-index-updated (old new)
  "Broadcast index updates and renames from OLD to NEW metadata."
  (when webx-apps--server
    (let ((hub (webx-server-ws-hub webx-apps--server)))
      (seq-do
       (lambda (note)
         (when-let* ((before (seq-find
                             (lambda (previous)
                               (equal (plist-get previous :id) (plist-get note :id))) old)))
           (unless (equal (plist-get before :path) (plist-get note :path))
             (webx-ws-broadcast hub "note-renamed"
                                (denote-web-routes--public-note note))))) new)
      (webx-ws-broadcast hub "index-updated" (list :count (length new))))))

(defun denote-web-routes ()
  "Return the Denote application's route table."
  (list (webx-route 'POST "/api/notes" #'denote-web-mutate-note)
        (webx-route 'POST "/api/notes/:id/retag" #'denote-web-mutate-note)
        (webx-route 'POST "/api/notes/:id/rename" #'denote-web-mutate-note)
        (webx-route 'GET "/api/repo/status" #'denote-web-sync-status)
        (webx-route 'POST "/api/repo/sync" #'denote-web-sync-trigger)
        (webx-route 'GET "/browse" #'denote-web-text-browse)
        (webx-route 'GET "/tags" #'denote-web-text-tags)
        (webx-route 'GET "/tags/:tag" #'denote-web-text-tag)
        (webx-route 'GET "/read/:id" #'denote-web-text-note)
        (webx-route 'GET "/api/notes" #'denote-web-routes-index)
        (webx-route 'GET "/" #'denote-web-routes-shell)
        (webx-route 'GET "/n/:id" #'denote-web-routes-shell)
        (webx-route 'GET "/tree/:seq" #'denote-web-routes-shell)
        (webx-route 'GET "/seq/:seq" #'denote-web-routes-redirect)
        (webx-route 'GET "/api/index.json" #'denote-web-routes-index)
        (webx-route 'GET "/api/notes/:id" #'denote-web-routes-note)
        (webx-route 'GET "/api/search" #'denote-web-routes-search)
        (webx-route 'GET "/src/:filename" #'denote-web-routes-source)
        (webx-route 'GET "/:filename" #'denote-web-routes-redirect)))

(provide 'denote-web-routes)
;;; denote-web-routes.el ends here
