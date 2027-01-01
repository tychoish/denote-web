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

(defcustom denote-web-full-width t
  "When non-nil, render the Denote browser shell at full viewport width.
When nil, constrain the shell to `webx''s centered container width."
  :type 'boolean
  :group 'denote-web)

(defcustom denote-web-content-max-width nil
  "Optional CSS `max-width' for the note reading pane (for example \"80ch\").
When nil, the reading pane spans the full available width."
  :type '(choice (const :tag "Full width" nil)
                 (string :tag "CSS max-width"))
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

(defun denote-web-routes--note-created-time (id)
  "Decode Denote identifier ID (`YYYYMMDDTHHMMSS') to an Emacs time, or nil."
  (when (stringp id)
    (ignore-errors (denote-valid-date-p id))))

(defun denote-web-routes--note-created (id)
  "Format Denote identifier ID creation timestamp, or nil."
  (when-let* ((time (denote-web-routes--note-created-time id)))
    (format-time-string "%Y-%m-%d %H:%M" time)))

(defun denote-web-routes--note-age (id)
  "Return human-readable age string for Denote identifier ID, or nil."
  (when-let* ((time (denote-web-routes--note-created-time id)))
    (let ((days (max 0 (floor (/ (float-time (time-subtract (current-time) time))
                                 86400.0)))))
      (cond
       ((= days 0) "today")
       ((< days 30) (format "%dd" days))
       ((< days 365) (format "%dmo" (floor (/ days 30.0))))
       (t (format "%dy" (floor (/ days 365.0))))))))

(defun denote-web-routes--dom-words-text (node)
  "Collect visible text from parsed DOM NODE with block boundaries separated."
  (cond
   ((stringp node) node)
   ((not (consp node)) "")
   ((memq (dom-tag node) '(script style)) "")
   (t
    (let ((sep (if (memq (dom-tag node)
                         '(a abbr b cite code del em i kbd mark q s samp small span strong sub sup u))
                   "" " ")))
      (concat sep
              (mapconcat #'denote-web-routes--dom-words-text (dom-children node) "")
              sep)))))

(defun denote-web-routes--word-count (html)
  "Return approximate plain-text word count of rendered HTML string."
  (if (and (stringp html) (not (string-empty-p html)))
      (let* ((document (with-temp-buffer
                         (insert html)
                         (libxml-parse-html-region (point-min) (point-max))))
             (body (or (car (dom-by-tag document 'body)) document))
             (text (denote-web-routes--dom-words-text body)))
        (length (split-string text "[[:space:]\u00a0]+" t)))
    0))

(defun denote-web-routes--request-silo (request)
  "Resolve active silo from REQUEST path or query params, or nil.
Returns nil when `denote-web-enable-silos' is nil for a non-default
silo, or when the silo is unknown or unavailable."
  (let* ((param (or (and request (webx-request-param request "silo"))
                    (and request (webx-request-query-param request "silo"))))
         (silo (denote-web-silo-resolve param)))
    (when (and silo (plist-get silo :available-p))
      silo)))

(defun denote-web-routes--switcher-silos ()
  "Return silos eligible for display in shell switcher UI."
  (let ((silos (denote-web-silo-list)))
    (if denote-web-silo-include-missing
        silos
      (seq-filter (lambda (silo) (plist-get silo :available-p)) silos))))

(defun denote-web-routes--include-journal-p (request)
  "Return non-nil when unsequenced journal notes should appear for REQUEST."
  (when denote-web-enable-journal
    (let ((raw (and request (webx-request-query-param request "includeJournal"))))
      (cond
       ((member raw '("true" "1")) t)
       ((member raw '("false" "0")) nil)
       (t (and denote-web-include-journal t))))))

(defun denote-web-routes--public-silo (silo)
  "Convert silo plist SILO to a JSON-safe public representation."
  (let* ((id (plist-get silo :id))
         (counts (denote-web-index-silo-counts id)))
    (list :id id
          :label (plist-get silo :label)
          :default (if (plist-get silo :default-p) t :false)
          :available (if (plist-get silo :available-p) t :false)
          :noteCount (plist-get counts :note-count)
          :journalCount (if denote-web-enable-journal
                            (plist-get counts :journal-count)
                          0))))

(defun denote-web-routes--public-silos ()
  "Return JSON-safe representations of all configured silos."
  (seq-map #'denote-web-routes--public-silo (denote-web-silo-list)))

(defun denote-web-routes-silos (_request)
  "Return configured silos and feature state as JSON."
  (webx-json
   (list :enableSilos (if denote-web-enable-silos t :false)
         :defaultSilo denote-web-silo-default-id
         :silos (vconcat (denote-web-routes--public-silos)))))

(defun denote-web-routes--journal-entries (silo-id)
  "Return all indexed journal notes belonging to SILO-ID."
  (seq-filter (lambda (note) (plist-get note :is-journal))
              (denote-web-index-notes silo-id t)))

(defun denote-web-routes--journal-summary (silo)
  "Return journal metadata summary plist for SILO, or nil when disabled."
  (when denote-web-enable-journal
    (let* ((silo-id (plist-get silo :id))
           (jcfg (denote-web-journal-config (plist-get silo :root)))
           (count (length (denote-web-routes--journal-entries silo-id))))
      (list :available (if (plist-get jcfg :available-p) t :false)
            :upstreamLoaded (if (plist-get jcfg :upstream-loaded-p) t :false)
            :directory (or (plist-get jcfg :directory) "")
            :count count))))

(defun denote-web-routes--parse-int-param (raw name min-val max-val)
  "Parse RAW as an integer NAME between MIN-VAL and MAX-VAL."
  (unless (and (stringp raw) (string-match-p "\\`[0-9]+\\'" raw))
    (user-error "%s must be a positive integer" name))
  (let ((num (string-to-number raw)))
    (when (or (< num min-val) (> num max-val))
      (user-error "%s must be between %d and %d" name min-val max-val))
    num))

(defun denote-web-routes--public-journal-calendar (calendar)
  "Convert journal CALENDAR plist to a JSON-safe object."
  (let ((days-table (make-hash-table :test #'equal)))
    (dolist (pair (plist-get calendar :days))
      (setf (map-elt days-table (number-to-string (car pair))) (cdr pair)))
    (list :year (plist-get calendar :year)
          :month (plist-get calendar :month)
          :daysInMonth (plist-get calendar :days-in-month)
          :firstWeekday (plist-get calendar :first-weekday)
          :days days-table)))

(defun denote-web-routes--public-journal-groups (groups)
  "Convert grouped journal entries GROUPS to a JSON-safe vector."
  (vconcat
   (seq-map
    (lambda (year-group)
      (list :year (plist-get year-group :year)
            :months
            (vconcat
             (seq-map
              (lambda (month-group)
                (list :month (plist-get month-group :month)
                      :key (plist-get month-group :key)
                      :entries (vconcat (seq-map #'denote-web-routes--public-note
                                                 (plist-get month-group :entries)))))
              (plist-get year-group :months)))))
    groups)))

(defun denote-web-routes-journal (request)
  "Return opt-in journal timeline and calendar metadata for REQUEST."
  (if (not denote-web-enable-journal)
      (webx-error 404 "Journal is disabled")
    (let ((silo (denote-web-routes--request-silo request)))
      (if (null silo)
          (webx-error 404 "Unknown or unavailable silo")
        (condition-case err
            (let* ((silo-id (plist-get silo :id))
                   (jcfg (denote-web-journal-config (plist-get silo :root)))
                   (entries (denote-web-routes--journal-entries silo-id))
                   (months (denote-web-journal-months entries))
                   (latest (car months))
                   (now (decode-time (current-time)))
                   (year-raw (webx-request-query-param request "year"))
                   (month-raw (webx-request-query-param request "month"))
                   (year (if (and year-raw (not (string-empty-p year-raw)))
                             (denote-web-routes--parse-int-param year-raw "year" 1 9999)
                           (or (plist-get latest :year) (nth 5 now))))
                   (month (if (and month-raw (not (string-empty-p month-raw)))
                              (denote-web-routes--parse-int-param month-raw "month" 1 12)
                            (or (plist-get latest :month) (nth 4 now))))
                   (calendar (denote-web-journal-month-calendar entries year month))
                   (groups (denote-web-journal-group entries)))
              (webx-json
               (list :silo silo-id
                     :available (if (plist-get jcfg :available-p) t :false)
                     :upstreamLoaded (if (plist-get jcfg :upstream-loaded-p) t :false)
                     :directory (or (plist-get jcfg :directory) "")
                     :count (length entries)
                     :year year
                     :month month
                     :months (vconcat months)
                     :calendar (denote-web-routes--public-journal-calendar calendar)
                     :groups (denote-web-routes--public-journal-groups groups))))
          (user-error (webx-error 400 (error-message-string err))))))))

(defun denote-web-routes--public-note (note)
  "Convert indexed NOTE to a JSON-safe public representation."
  (let ((id (plist-get note :id))
        (links (plist-get note :links))
        (is-journal (and denote-web-enable-journal (plist-get note :is-journal))))
    (list :id id :title (plist-get note :title)
          :sequence (or (plist-get note :sequence) "")
          :filename (file-name-nondirectory (or (plist-get note :path) ""))
          :directory (file-name-directory (or (plist-get note :path) ""))
          :silo (or (plist-get note :silo) denote-web-silo-default-id)
          :isJournal (if is-journal t :false)
          :journalDate (when is-journal (plist-get note :journal-date))
          :created (denote-web-routes--note-created id)
          :age (denote-web-routes--note-age id)
          :linkCount (length links)
          :modified (when-let* ((time (car (plist-get note :mtime))))
                      (format-time-string "%Y-%m-%d %H:%M" time))
          :tags (vconcat (plist-get note :tags)))))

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

(defun denote-web-routes-index (request)
  "Return the warm index for REQUEST without rescanning disk."
  (let ((silo (denote-web-routes--request-silo request)))
    (if (null silo)
        (webx-error 404 "Unknown or unavailable silo")
      (let* ((silo-id (plist-get silo :id))
             (include-journal (denote-web-routes--include-journal-p request))
             (scoped (denote-web-index-notes silo-id include-journal))
             (notes (if denote-web-include-unsequenced
                        scoped
                      (seq-filter (lambda (note)
                                    (not (string-empty-p (or (plist-get note :sequence) ""))))
                                  scoped))))
        (webx-json
         (list :silo silo-id
               :silos (vconcat (denote-web-routes--public-silos))
               :enableSilos (if denote-web-enable-silos t :false)
               :includeMissingSilos (if denote-web-silo-include-missing t :false)
               :enableJournal (if denote-web-enable-journal t :false)
               :includeJournal (if include-journal t :false)
               :journal (denote-web-routes--journal-summary silo)
               :tags (vconcat (delete-dups
                               (seq-mapcat (lambda (note) (copy-sequence (plist-get note :tags)))
                                           notes)))
               :views (vconcat (denote-web-routes--saved-views))
               :mutations (if denote-web-allow-mutations t :false)
               :repoSync (if denote-web-allow-repo-sync t :false)
               :includeUnsequenced (if denote-web-include-unsequenced t :false)
               :notes (vconcat (seq-map #'denote-web-routes--public-note notes))))))))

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
               (word-count (denote-web-routes--word-count html))
               (link-count (length (plist-get note :links)))
               (backlink-count (length backlinks))
               (stats (list :created (denote-web-routes--note-created id)
                            :age (denote-web-routes--note-age id)
                            :modified (when-let* ((time (car (plist-get note :mtime))))
                                        (format-time-string "%Y-%m-%d %H:%M" time))
                            :wordCount word-count
                            :linkCount link-count
                            :backlinkCount backlink-count))
               (journal-info
                (when (and denote-web-enable-journal (plist-get note :is-journal))
                  (let* ((note-silo (or (plist-get note :silo) denote-web-silo-default-id))
                         (entries (denote-web-routes--journal-entries note-silo))
                         (neighbors (denote-web-journal-neighbors entries id)))
                    (list :date (plist-get note :journal-date)
                          :prev (when-let* ((prev (plist-get neighbors :prev)))
                                  (denote-web-routes--public-note prev))
                          :next (when-let* ((next (plist-get neighbors :next)))
                                  (denote-web-routes--public-note next))))))
               (payload (append
                         (list :note (denote-web-routes--public-note note)
                               :stats stats
                               :backlinks (vconcat (seq-map #'denote-web-routes--public-note backlinks))
                               :breadcrumbs (vconcat (seq-map #'denote-web-routes--public-note breadcrumbs))
                               :series (vconcat (seq-map #'denote-web-routes--public-note series))
                               :frontmatter frontmatter
                               :html html)
                         (when journal-info (list :journal journal-info))))
               (resp (webx-json payload))
               (dur-ms (denote-web-routes--request-duration-ms request))
               (payload-bytes (denote-web-routes--utf8-bytes (webx-response-body resp)))
               (html-bytes (denote-web-routes--utf8-bytes html))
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

(defun denote-web-routes-journal-shell (request)
  "Render the Denote shell focused on the opt-in journal view for REQUEST."
  (if (not denote-web-enable-journal)
      (webx-error 404 "Journal is disabled")
    (denote-web-routes-shell request t)))

(defun denote-web-routes--silo-switcher (silo-id switcher-silos)
  "Build the header silo switcher select for SILO-ID over SWITCHER-SILOS."
  (when (and denote-web-enable-silos (> (length switcher-silos) 1))
    `(div ((class . "denote-silo-switcher"))
          (label ((class . "webx-sr-only") (for . "denote-silo-select")) "Silo")
          (select ((id . "denote-silo-select")
                   (class . "webx-select denote-silo-select")
                   (aria-label . "Denote silo"))
                  ,@(seq-map
                     (lambda (entry)
                       (let* ((sid (plist-get entry :id))
                              (avail (plist-get entry :available-p))
                              (label (if avail
                                         (plist-get entry :label)
                                       (concat (plist-get entry :label) " (unavailable)")))
                              (attrs (delq nil
                                           (list (cons 'value sid)
                                                 (when (equal sid silo-id)
                                                   '(selected . "selected"))
                                                 (unless avail
                                                   '(disabled . "disabled"))))))
                         `(option ,attrs ,label)))
                     switcher-silos)))))

(defun denote-web-routes-shell (request &optional journal-view-p)
  "Render the responsive Denote shell for REQUEST.
When JOURNAL-VIEW-P is non-nil, activate the journal panel initially."
  (let* ((prefix (webx-request-prefix request))
         (id (webx-request-param request "id"))
         (note (and id (denote-web-index-get id)))
         (silo-param (webx-request-param request "silo"))
         (silo (cond
                ((and silo-param (not (string-empty-p silo-param)))
                 (denote-web-routes--request-silo request))
                (note (or (denote-web-silo-resolve (plist-get note :silo))
                          (denote-web-routes--request-silo request)))
                (t (denote-web-routes--request-silo request))))
         (scope (or (webx-request-param request "seq")
                    (webx-request-query-param request "prefix") ""))
         (controls-display (denote-web-routes--controls-display request))
         (display-persistence (symbol-name denote-web-display-persistence))
         (reader-max-width (and (stringp denote-web-content-max-width)
                                (not (string-empty-p denote-web-content-max-width))
                                denote-web-content-max-width)))
    (cond
     ((and id (not note))
      (webx-error 404 "Unknown note"))
     ((null silo)
      (webx-error 404 "Unknown or unavailable silo"))
     (t
      (let* ((silo-id (plist-get silo :id))
             (silo-base (denote-web-silo-base-path silo-id prefix))
             (switcher-silos (and denote-web-enable-silos (denote-web-routes--switcher-silos)))
             (silo-switcher (denote-web-routes--silo-switcher silo-id switcher-silos))
             (initial-tab (cond (id "reader") (journal-view-p "journal") (t "tree")))
             (app-attrs
              (delq nil
                    `((id . "denote-app") (data-prefix . ,prefix) (data-scope . ,scope)
                      (data-silo . ,silo-id)
                      (data-enable-silos . ,(if denote-web-enable-silos "true" "false"))
                      (data-include-missing-silos
                       . ,(if denote-web-silo-include-missing "true" "false"))
                      (data-enable-journal . ,(if denote-web-enable-journal "true" "false"))
                      (data-include-journal
                       . ,(if (and denote-web-enable-journal denote-web-include-journal)
                              "true" "false"))
                      (data-note-id . ,(or id "")) (data-tab . ,initial-tab)
                      (data-library-collapsed . "true")
                      (data-full-width . ,(if denote-web-full-width "true" "false"))
                      (data-controls-display . ,controls-display)
                      (data-display-persistence . ,display-persistence)
                      (data-tree-initial . ,(symbol-name denote-web-tree-initial-state))
                      (data-show-series . ,(symbol-name denote-web-show-series))
                      (data-show-metadata . "true")
                      ,(when reader-max-width
                         `(style . ,(format "--denote-reader-max-width:%s" reader-max-width)))))))
        (webx-html
         (webx-dom-render
          (webx-dom-page
           :title "Denote"
           :full-bleed denote-web-full-width
           :head-extra (denote-web-ui-font-head)
           :header nil
           :scripts (list (concat prefix "/static/denote-app.mjs"))
           :body
           `(div ,app-attrs
                 (noscript nil
                           (p nil (a ((href . ,(concat silo-base "/browse")))
                                     "Browse the plain note index")))
                 ,(webx-brand-header
                   :logo "d."
                   :wordmark "Denote"
                   :href (concat silo-base "/")
                   :title "Denote home"
                   :controls
                   (delq nil
                         (list
                          silo-switcher
                          `(div ((class . "denote-sidebar-controls"))
                                (button ((id . "denote-toggle-library") (type . "button")
                                         (class . "webx-btn webx-btn--secondary")
                                         (aria-expanded . "false") (aria-controls . "denote-library")
                                         (aria-label . "Filter") (title . "Open filters"))
                                        ,@(webx-control-content "◧" "Filter"))
                                ,@(when denote-web-enable-journal
                                    `((button ((id . "denote-toggle-journal") (type . "button")
                                               (class . "webx-btn webx-btn--secondary")
                                               (aria-pressed . ,(if journal-view-p "true" "false"))
                                               (aria-controls . "denote-journal")
                                               (aria-label . "Journal") (title . "Toggle journal view"))
                                              ,@(webx-control-content "◷" "Journal"))))
                                (button ((id . "denote-toggle-table") (type . "button")
                                         (class . "webx-btn webx-btn--secondary")
                                         (aria-pressed . "false") (aria-controls . "denote-table")
                                         (aria-label . "Table") (title . "Toggle table view"))
                                        ,@(webx-control-content "▤" "Table"))
                                (button ((id . "denote-toggle-list") (type . "button")
                                         (class . "webx-btn webx-btn--secondary")
                                         (aria-expanded . "true") (aria-controls . "denote-list-sidebar")
                                         (aria-label . "Tree") (title . "Toggle tree sidebar"))
                                        ,@(webx-control-content "☰" "Tree")))
                          `(a ((id . "denote-text-link") (class . "webx-header-link")
                               (href . ,(concat silo-base "/browse"))
                               (aria-label . "Plain text index") (title . "Plain text index"))
                              ,@(webx-control-content "¶" "Text"))
                          `(button ((id . "denote-command-trigger") (type . "button")
                                    (class . "webx-btn webx-btn--secondary")
                                    (aria-label . "Find a note") (title . "Find a note (Ctrl / ⌘ K)"))
                                   ,@(webx-control-content "⌕" "Find")
                                   (kbd ((class . "webx-keyboard-hint")) "⌘K"))
                          (webx-display-menu
                           :id "denote-theme"
                           :label "Display"
                           :icon "◐"
                           :controls-display controls-display
                           :extra
                           '((div ((class . "webx-display-group") (role . "group")
                                   (aria-label . "Layout"))
                                  (span ((class . "webx-display-heading")) "Layout")
                                  (label ((class . "webx-display-toggle"))
                                         (input ((id . "denote-opt-metadata") (type . "checkbox")
                                                 (checked . "checked")))
                                         "Show note metadata box")))))))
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
                        ,@(when denote-web-enable-journal
                            `((label ((class . "denote-checkbox"))
                                     (input ,(delq nil
                                                   (list '(id . "denote-include-journal")
                                                         '(type . "checkbox")
                                                         (when denote-web-include-journal
                                                           '(checked . "checked")))))
                                     "Include journal")))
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
                      ,@(when denote-web-enable-journal
                          `((section ((id . "denote-journal") (data-webx-panel . "journal")
                                      (aria-label . "Journal")) " ")))
                      (section ((id . "denote-table") (data-webx-panel . "table") (aria-label . "Note table")) " ")
                      (article ((id . "denote-reader") (data-webx-panel . "reader")) ""))
                 ,(webx-command-menu
                   :id "denote-palette" :title "Find a note, view, or setting…"
                   :search-label "Search notes, views, and settings"
                   :preview t))
           :styles (list (webx-view-stylesheet) (denote-web-ui-styles))))))))))

(defun denote-web-routes--search-dirs (&optional silo)
  "Return readable search directories for SILO (plus external journal dir)."
  (let* ((root (or (plist-get silo :root)
                   (car (denote-directories))))
         (dirs (when (and (stringp root) (file-directory-p root))
                 (list (file-name-as-directory (expand-file-name root))))))
    (when (and denote-web-enable-journal root)
      (let* ((jcfg (denote-web-journal-config root))
             (jdir (plist-get jcfg :directory)))
        (when (and (plist-get jcfg :external-p)
                   (plist-get jcfg :available-p)
                   (stringp jdir))
          (push (file-name-as-directory (expand-file-name jdir)) dirs))))
    (delete-dups (nreverse dirs))))

(defun denote-web-routes--shared-git-root (dirs)
  "Return common dominating `.git' root for DIRS, or nil."
  (when dirs
    (let* ((roots (seq-map (lambda (dir) (locate-dominating-file dir ".git")) dirs))
           (first (car roots)))
      (when (and first (seq-every-p (lambda (r) (equal r first)) roots))
        first))))

(defun denote-web-routes--search-command (query &optional silo)
  "Choose an asynchronous literal search command for QUERY scoped to SILO."
  (let* ((dirs (denote-web-routes--search-dirs silo))
         (root (car dirs))
         (git-root (and (executable-find "git")
                        (denote-web-routes--shared-git-root dirs))))
    (cond
     ((null dirs) nil)
     ((executable-find "rg")
      (list :root root :command
            (append (list "rg" "--files-with-matches" "--null" "--fixed-strings" "--" query)
                    dirs)))
     (git-root
      (list :root git-root :command
            (append (list "git" "grep" "--untracked" "-lFz" "-e" query "--")
                    (seq-map (lambda (dir) (file-relative-name dir git-root)) dirs))))
     ((executable-find "grep")
      (list :root root :command
            (append (list "grep" "-rlFZ" "-e" query "--") dirs)))
     (t nil))))

(defun denote-web-routes-search (request)
  "Search note contents asynchronously for literal query in REQUEST."
  (let* ((query (webx-request-query-param request "q"))
         (silo (denote-web-routes--request-silo request)))
    (cond
     ((or (null query) (string-empty-p query)) (webx-error 400 "Missing query"))
     ((null silo) (webx-error 404 "Unknown or unavailable silo"))
     (t
      (let ((search (denote-web-routes--search-command query silo)))
        (if (not search)
            (webx-error 503 "No content search backend")
          (let* ((silo-id (plist-get silo :id))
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
                           (list :silo silo-id
                                 :ids
                                 (vconcat
                                  (delq nil
                                        (seq-map
                                         (lambda (path)
                                           (when-let* ((id (map-elt denote-web-index--paths
                                                                    (expand-file-name path root))))
                                             (let ((note (denote-web-index-get id)))
                                               (when (or (null note)
                                                         (equal silo-id
                                                                (or (plist-get note :silo)
                                                                    denote-web-silo-default-id)))
                                                 id))))
                                         (split-string (buffer-string) "\0" t)))))))))
                   (kill-buffer buffer))))))
          :async))))))

(defun denote-web-routes--changed-silos (old new)
  "Return deduplicated silo IDs whose entries differ between OLD and NEW."
  (let ((before (make-hash-table :test #'equal))
        (after (make-hash-table :test #'equal))
        (changed nil))
    (dolist (note old)
      (setf (map-elt before (plist-get note :id)) note))
    (dolist (note new)
      (let* ((id (plist-get note :id))
             (prev (map-elt before id)))
        (setf (map-elt after id) note)
        (unless (equal prev note)
          (push (or (plist-get note :silo) denote-web-silo-default-id) changed)
          (when prev
            (push (or (plist-get prev :silo) denote-web-silo-default-id) changed)))))
    (dolist (note old)
      (unless (map-elt after (plist-get note :id))
        (push (or (plist-get note :silo) denote-web-silo-default-id) changed)))
    (delete-dups changed)))

(defun denote-web-routes-index-updated (old new)
  "Broadcast index updates and renames from OLD to NEW metadata."
  (when-let* ((hub (webx-apps-ws-hub)))
    (seq-do
     (lambda (note)
       (when-let* ((before (seq-find
                           (lambda (previous)
                             (equal (plist-get previous :id) (plist-get note :id))) old)))
         (unless (equal (plist-get before :path) (plist-get note :path))
           (webx-ws-broadcast hub "note-renamed"
                              (denote-web-routes--public-note note)))))
     new)
    (let* ((all-silos (delete-dups
                       (seq-map (lambda (n) (or (plist-get n :silo) denote-web-silo-default-id))
                                (append old new))))
           (changed (denote-web-routes--changed-silos old new))
           (active (or changed all-silos (list denote-web-silo-default-id)))
           (single-silo (when (= (length active) 1) (car active))))
      (webx-ws-broadcast hub "index-updated"
                         (list :count (length new)
                               :silo single-silo
                               :silos (vconcat active))))))

(defun denote-web-routes ()
  "Return the Denote application's route table."
  (list (webx-route 'POST "/api/notes" #'denote-web-mutate-note)
        (webx-route 'POST "/api/notes/:id/retag" #'denote-web-mutate-note)
        (webx-route 'POST "/api/notes/:id/rename" #'denote-web-mutate-note)
        (webx-route 'GET "/api/repo/status" #'denote-web-sync-status)
        (webx-route 'POST "/api/repo/sync" #'denote-web-sync-trigger)
        (webx-route 'GET "/api/silos" #'denote-web-routes-silos)
        (webx-route 'GET "/api/journal" #'denote-web-routes-journal)
        (webx-route 'POST "/api/journal" #'denote-web-mutate-journal)
        (webx-route 'GET "/browse" #'denote-web-text-browse)
        (webx-route 'GET "/journal/browse" #'denote-web-text-journal)
        (webx-route 'GET "/tags" #'denote-web-text-tags)
        (webx-route 'GET "/tags/:tag" #'denote-web-text-tag)
        (webx-route 'GET "/read/:id" #'denote-web-text-note)
        (webx-route 'GET "/s/:silo/" #'denote-web-routes-shell)
        (webx-route 'GET "/s/:silo/tree/:seq" #'denote-web-routes-shell)
        (webx-route 'GET "/s/:silo/journal" #'denote-web-routes-journal-shell)
        (webx-route 'GET "/s/:silo/browse" #'denote-web-text-browse)
        (webx-route 'GET "/s/:silo/journal/browse" #'denote-web-text-journal)
        (webx-route 'GET "/s/:silo/tags" #'denote-web-text-tags)
        (webx-route 'GET "/s/:silo/tags/:tag" #'denote-web-text-tag)
        (webx-route 'GET "/api/notes" #'denote-web-routes-index)
        (webx-route 'GET "/" #'denote-web-routes-shell)
        (webx-route 'GET "/journal" #'denote-web-routes-journal-shell)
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
