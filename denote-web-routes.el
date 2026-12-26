;;; denote-web-routes.el --- Denote HTTP and search handlers -*- lexical-binding: t; -*-
;;; Commentary:
;; HTTP handlers for mounting in the shared webx host.
;;; Code:
(require 'denote-web-render)
(require 'denote-web-text)
(require 'webx-apps)
(require 'webx-dom)
(require 'dom)
(require 'denote-web-sync)
(require 'denote-web-mutate)
(defvar denote-web-allow-mutations)
(defvar denote-web-allow-repo-sync)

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
  (webx-json (list :tags (vconcat (delete-dups (seq-mapcat (lambda (note) (copy-sequence (plist-get note :tags)))
                                                     (map-values denote-web-index--ids))))
                   :views (vconcat (denote-web-routes--saved-views))
                   :mutations (if denote-web-allow-mutations t :false)
                   :repoSync (if denote-web-allow-repo-sync t :false)
                   :notes (vconcat (seq-map #'denote-web-routes--public-note
                                           (map-values denote-web-index--ids))))))

(defun denote-web-routes-note (request)
  "Return rendered content for the ID in REQUEST."
  (let ((id (webx-request-param request "id")))
    (if-let* ((note (denote-web-index-get id)))
        (webx-json (list :note (denote-web-routes--public-note note)
                         :backlinks (vconcat (seq-map #'denote-web-routes--public-note
                                                   (denote-web-render-backlinks id)))
                         :breadcrumbs (vconcat (seq-map #'denote-web-routes--public-note
                                                      (denote-web-render-breadcrumbs id)))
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
         :header (webx-dom-header
                  "Denote" :actions
                  (list `(a ((href . ,(concat prefix "/browse"))) "Text view")))
         :scripts (list (concat prefix "/static/denote-app.mjs"))
         :body
         `(div ((id . "denote-app") (data-prefix . ,prefix) (data-scope . ,scope)
                (data-note-id . ,(or id "")) (data-tab . ,(if id "reader" "tree")))
               (div ((class . "denote-toolbar"))
                    (label ((for . "denote-filter")) "Filter / Ctrl+K")
                    (input ((id . "denote-filter") (type . "search")
                            (value . ,(or (webx-request-query-param request "filter") ""))
                            (placeholder . "+tag -tag (or +one +two) seq:7a")))
                    (label ((for . "denote-view")) "Saved view")
                    (select ((id . "denote-view")) (option ((value . "")) "Choose a saved view"))
                    (label ((for . "denote-scope")) "Sequence prefix")
                    (input ((id . "denote-scope") (value . ,scope)))
                    (label ((for . "denote-depth")) "Depth (0 = all)")
                    (input ((id . "denote-depth") (type . "number") (min . "0") (value . "0")))
                    (p ((id . "denote-status") (role . "status") (aria-live . "polite")) "Loading notes…")
                    (label nil
                           (input ((id . "denote-unsequenced") (type . "checkbox") (checked . "checked")))
                           "Unsequenced")
                    (nav ((id . "denote-breadcrumbs") (aria-label . "Sequence ancestors")) " ")
                    (div ((id . "denote-actions")) " "))
               (nav ((class . "denote-tabs") (aria-label . "Views"))
                    ,@(seq-map (lambda (tab)
                                 `(button ((type . "button") (data-webx-tab . ,tab)) ,(capitalize tab)))
                               '("tree" "table" "reader" "search")))
               (div ((class . "denote-panels"))
                    (section ((id . "denote-tree") (data-webx-panel . "tree") (aria-label . "Note hierarchy")) " ")
                    (section ((id . "denote-table") (data-webx-panel . "table") (aria-label . "Note table")) " ")
                    (article ((id . "denote-reader") (data-webx-panel . "reader"))
                             (p nil "Choose a note to read."))
                    (section ((id . "denote-search") (data-webx-panel . "search"))
                             (form ((id . "denote-content-search"))
                                   (label ((for . "denote-content-query")) "Search note contents")
                                   (input ((id . "denote-content-query") (type . "search") (required . "required")))
                                   (button ((type . "submit")) "Search"))
                             (div ((id . "denote-results")) " "))))
         :styles
         '(((".denote-toolbar" (position . "sticky") (top . "0") (z-index . "2")
                                (background . "var(--bg-main)") (padding . "0.5rem"))
            ("input,select,button,summary,a" (min-height . "44px"))
            ("button,summary,a" (padding . "0.5rem") (display . "inline-block"))
            ("summary" (display . "list-item"))
            ("input,select" (font-size . "16px") (max-width . "100%"))
            (".denote-panels" (display . "grid") (grid-template-columns . "minmax(16rem,1fr) minmax(0,2fr)") (gap . "1rem"))
            ("[data-webx-panel]" (display . "none") (overflow-x . "auto"))
            ("#denote-reader" (display . "block") (overflow-wrap . "anywhere"))
            ("[data-tab=tree] #denote-tree,[data-tab=table] #denote-table,[data-tab=search] #denote-search" (display . "block"))
            ("[data-tab=reader] #denote-reader" (grid-column . "1 / -1"))
            (".dimmed" (opacity . "0.55"))
            ("td,th" (padding . "0.5rem") (text-align . "left"))
            ("#denote-results a,#denote-reader nav a,#denote-reader section a" (display . "block"))))
         :extra-css
         "@media(max-width:767px){.denote-panels{display:block}#denote-reader{display:none}[data-tab=reader] #denote-reader{display:block}.denote-tabs{position:fixed;bottom:0;left:0;right:0;display:flex;justify-content:space-around;background:Canvas;z-index:3;padding-bottom:env(safe-area-inset-bottom)}#denote-app{padding-bottom:5rem}.denote-toolbar{position:relative}.denote-tabs button{font-size:16px;min-height:44px}}"))))))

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
