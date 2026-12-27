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
(defvar denote-web-allow-mutations)
(defvar denote-web-allow-repo-sync)
(defvar denote-web-include-unsequenced t)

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

(defun denote-web-routes-note (request)
  "Return rendered content for the ID in REQUEST."
  (let ((id (webx-request-param request "id")))
    (if-let* ((note (denote-web-index-get id)))
        (webx-json (list :note (denote-web-routes--public-note note)
                         :backlinks (vconcat (seq-map #'denote-web-routes--public-note
                                                   (denote-web-render-backlinks id)))
                         :breadcrumbs (vconcat (seq-map #'denote-web-routes--public-note
                                                      (denote-web-render-breadcrumbs id)))
                         :frontmatter (denote-web-render-frontmatter id)
                         :html (denote-web-render-note id (webx-request-prefix request))))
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
                    (webx-request-query-param request "prefix") "")))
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
                (data-library-collapsed . "true"))
               (noscript nil
                         (p nil (a ((href . ,(concat prefix "/browse")))
                                   "Browse the plain note index")))
               (header ((class . "denote-header"))
                       (a ((class . "denote-brand") (href . ,(concat prefix "/browse"))
                           (title . "Denote note index"))
                          (span ((class . "denote-logo-mark") (aria-hidden . "true")) "d.")
                          (span ((class . "denote-wordmark")) "Denote"))
                       (div ((class . "denote-header-controls"))
                            (div ((class . "denote-sidebar-controls"))
                                 (button ((id . "denote-toggle-library") (type . "button")
                                          (aria-expanded . "false") (aria-controls . "denote-library")
                                          (aria-label . "Library") (title . "Open library filters"))
                                         (span ((class . "denote-icon") (aria-hidden . "true")) "◧")
                                         (span ((class . "denote-btn-label")) "Library"))
                                 (button ((id . "denote-toggle-list") (type . "button")
                                          (aria-expanded . "true") (aria-controls . "denote-list-sidebar")
                                          (aria-label . "Notes") (title . "Toggle notes list"))
                                         (span ((class . "denote-icon") (aria-hidden . "true")) "☰")
                                         (span ((class . "denote-btn-label")) "Notes")))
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
                                                             (aria-pressed . "false")) "Sans")))))))
               (aside ((id . "denote-library") (class . "denote-toolbar")
                       (aria-label . "Library filters"))
                      (h2 nil "Library")
                      (label ((for . "denote-filter")) "Filter notes")
                      (input ((id . "denote-filter") (type . "search")
                              (value . ,(or (webx-request-query-param request "filter") ""))
                              (placeholder . "+tag, title, or seq:7a")))
                      (p ((class . "denote-filter-hint"))
                         "Syntax: +tag, -tag, seq:7a, or title text")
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
                           (nav ((class . "denote-tabs") (aria-label . "Views"))
                                ,@(seq-map (lambda (tab)
                                             `(button ((type . "button") (data-webx-tab . ,tab)) ,(capitalize tab)))
                                           '("tree" "table" "reader" "search")))
                           (section ((id . "denote-tree") (data-webx-panel . "tree") (aria-label . "Note hierarchy")) " ")
                           (section ((id . "denote-search") (data-webx-panel . "search"))
                                    (form ((id . "denote-content-search"))
                                          (label ((for . "denote-content-query")) "Search note contents")
                                          (input ((id . "denote-content-query") (type . "search") (required . "required")))
                                          (button ((type . "submit")) "Search"))
                                    (div ((id . "denote-results")) " ")))
                    (div ((id . "denote-list-resizer") (class . "denote-resizer")
                          (role . "separator") (aria-orientation . "vertical")
                          (aria-label . "Resize notes sidebar")
                          (aria-valuemin . "220") (aria-valuemax . "600")
                          (aria-valuenow . "340") (tabindex . "0")) "")
                    (section ((id . "denote-table") (data-webx-panel . "table") (aria-label . "Note table")) " ")
                    (article ((id . "denote-reader") (data-webx-panel . "reader"))
                             (p nil "Choose a note or use Find a note to search.")))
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
        (webx-route 'GET "/:filename" #'denote-web-routes-redirect)))

(provide 'denote-web-routes)
;;; denote-web-routes.el ends here
