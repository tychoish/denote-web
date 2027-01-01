;;; denote-web-text.el --- Server-rendered note browsing -*- lexical-binding: t; -*-
;;; Commentary:
;; Read-only HTML search and note pages usable without JavaScript or CSS.
;;; Code:
(require 'calendar)
(require 'denote-web-render)
(require 'webx-dom)
(require 'denote-web-ui)
(require 'url-util)

(defun denote-web-text--request-silo (request)
  "Resolve active silo from REQUEST path or query params, or nil."
  (let* ((param (or (and request (webx-request-param request "silo"))
                    (and request (webx-request-query-param request "silo"))))
         (silo (denote-web-silo-resolve param)))
    (when (and silo (plist-get silo :available-p))
      silo)))

(defun denote-web-text--switcher-silos ()
  "Return silos eligible for display in manual navigation links."
  (let ((silos (denote-web-silo-list)))
    (if denote-web-silo-include-missing
        silos
      (seq-filter (lambda (silo) (plist-get silo :available-p)) silos))))

(defun denote-web-text--include-journal-p (request)
  "Return non-nil when unsequenced journal notes should appear for REQUEST."
  (when denote-web-enable-journal
    (let ((raw (and request (webx-request-query-param request "includeJournal"))))
      (cond
       ((member raw '("1" "true")) t)
       ((member raw '("0" "false")) nil)
       (t (and denote-web-include-journal t))))))

(defun denote-web-text--journal-query-explicit-p (request)
  "Return raw `includeJournal' param from REQUEST when explicitly supplied."
  (let ((raw (and request (webx-request-query-param request "includeJournal"))))
    (when (member raw '("1" "true" "0" "false"))
      raw)))

(defun denote-web-text--silo-nav (prefix current-silo-id)
  "Build manual silo switcher links for PREFIX and CURRENT-SILO-ID."
  (let ((silos (and denote-web-enable-silos (denote-web-text--switcher-silos))))
    (when (> (length silos) 1)
      `(nav ((class . "denote-silo-nav") (aria-label . "Silos"))
            "Silos: "
            ,@(denote-web-text--interleave
               " | "
               (seq-map
                (lambda (silo)
                  (let* ((sid (plist-get silo :id))
                         (label (plist-get silo :label))
                         (avail (plist-get silo :available-p))
                         (href (concat (denote-web-silo-base-path sid prefix) "/browse")))
                    (cond
                     ((not avail) `(span ((class . "denote-silo-unavailable"))
                                         ,(concat label " (unavailable)")))
                     ((equal sid current-silo-id)
                      `(span ((aria-current . "true")) ,label))
                     (t `(a ((href . ,href)) ,label)))))
                silos))))))

(defun denote-web-text--page (title prefix children &optional silo-id)
  "Build a plain manual-style page with TITLE, PREFIX, and CHILDREN.
Optional SILO-ID scopes navigation links to that silo."
  (let* ((active-silo (or silo-id denote-web-silo-default-id))
         (base (denote-web-silo-base-path active-silo prefix))
         (silo-nav (denote-web-text--silo-nav prefix active-silo)))
    (webx-dom-page
     :title title :include-base-css nil
     :head-extra (denote-web-ui-font-head t)
     :styles `(((body (font-family . ,denote-web-ui-font-mono)
                      (font-size . "16px") (line-height . "1.6")
                      (background . "white") (color . "black")
                      (max-width . "80ch") (margin . "1.5rem auto") (padding . "0 1rem"))
                ("h1,h2,h3,h4,h5,h6,p,table,th,td,a,code,pre,kbd,samp" (font-family . "inherit"))
                ("h1,h2,h3" (line-height . "1.3"))
                (h1 (font-size . "1.25rem"))
                (a (color . "#0000aa") (text-decoration . "underline"))
                ("form[role=search]" (display . "flex") (gap . "0.4rem") (align-items . "center")
                                     (max-width . "32rem") (margin . "0.75rem 0"))
                ("form[role=search] input[type=search]" (flex . "1 1 auto") (min-width . "0"))
                ("input,button" (font . "inherit") (max-width . "100%")
                                (padding . "0.2rem 0.5rem"))
                (".webx-results" (list-style . "disc") (padding-left . "1.5rem"))
                (".webx-results li" (margin-bottom . "0.75rem"))
                (".denote-meta" (margin . "0") (font-size . "0.9em") (color . "#444"))
                (".denote-unlinked-ref" (color . "#555")
                                        (text-decoration . "underline dotted #888")
                                        (cursor . "help"))
                (".denote-silo-nav,.denote-journal-months,.denote-journal-nav"
                 (margin . "0.5rem 0"))
                (".denote-silo-unavailable" (color . "#555"))
                ("pre,table" (max-width . "100%") (overflow-x . "auto"))
                (img (max-width . "100%"))
                (main (overflow-wrap . "anywhere"))))
     :body (append
            (delq nil
                  (list `(nav ((aria-label . "Manual navigation"))
                              "File: Denote, Node: " ,title ", Up: "
                              (a ((href . ,(concat base "/browse"))) "Index")
                              " | " (a ((href . ,(concat base "/tags"))) "Tags")
                              ,@(when denote-web-enable-journal
                                  (list " | "
                                        `(a ((href . ,(concat base "/journal/browse")))
                                            "Journal")))
                              " | " (a ((href . ,(concat base "/"))) "Application"))
                        silo-nav
                        '(hr nil) `(h1 nil ,title)))
            children))))

(defun denote-web-text--tag-link (prefix tag)
  "Build a link to the tag listing for TAG under PREFIX."
  `(a ((href . ,(concat prefix "/tags/" (url-hexify-string tag)))) ,tag))

(defun denote-web-text--seq-link (prefix seq)
  "Build a link to browse sequence prefix SEQ under PREFIX."
  `(a ((href . ,(concat prefix "/browse?prefix=" (url-hexify-string seq)))) ,seq))

(defun denote-web-text--interleave (separator items)
  "Return a list with SEPARATOR placed between consecutive ITEMS."
  (when items
    (cons (car items)
          (seq-mapcat (lambda (item) (list separator item)) (cdr items)))))

(defun denote-web-text--src-link (prefix filename)
  "Build a compact raw-source link for FILENAME under PREFIX."
  `(a ((href . ,(concat prefix "/src/" (url-hexify-string filename)))
       (title . ,filename))
      "src"))

(defun denote-web-text--note-meta (note prefix &optional silo-base)
  "Build metadata paragraph with sequence, tags, and src links for NOTE.
PREFIX anchors raw source links.  SILO-BASE anchors sequence and tag links."
  (let* ((link-base (or silo-base prefix))
         (seq (plist-get note :sequence))
         (has-seq (and (stringp seq) (not (string-empty-p seq))))
         (tags (plist-get note :tags))
         (path (plist-get note :path))
         (filename (when (and (stringp path) (not (string-empty-p path)))
                     (file-name-nondirectory path)))
         (parts (delq nil
                      (list (when has-seq
                              (cons "seq: " (list (denote-web-text--seq-link link-base seq))))
                            (when tags
                              (cons "tags: "
                                    (denote-web-text--interleave
                                     ", "
                                     (seq-map (lambda (tag)
                                                (denote-web-text--tag-link link-base tag))
                                              tags))))
                            (when filename
                              (list (denote-web-text--src-link prefix filename)))))))
    (when parts
      `(div ((class . "denote-meta"))
            ,@(denote-web-text--interleave
               " · "
               (seq-map (lambda (part) (cons 'span (cons nil part))) parts))))))

(defun denote-web-text--results (notes prefix &optional empty-message silo-base)
  "Build a linked result list for NOTES under PREFIX.
Render EMPTY-MESSAGE when NOTES is empty.  Optional SILO-BASE scopes
metadata links while keeping reading links canonical under PREFIX."
  (if (seq-empty-p notes)
      `(p ((class . "webx-empty") (role . "status"))
          ,(or empty-message "No matching notes."))
    `(ul ((class . "webx-results"))
         ,@(seq-map
            (lambda (note)
              (let ((meta (denote-web-text--note-meta note prefix silo-base)))
                `(li nil
                     (a ((href . ,(concat prefix "/read/"
                                          (url-hexify-string (plist-get note :id)))))
                        ,(plist-get note :title))
                     ,@(when meta (list meta)))))
            notes))))

(defun denote-web-text--query-string (params)
  "Encode non-nil alist PARAMS as a URL query string."
  (mapconcat (lambda (pair)
               (concat (url-hexify-string (car pair))
                       "="
                       (url-hexify-string (cdr pair))))
             params "&"))

(defun denote-web-text--pagination (base-path query page more
                                              &optional tag seq-prefix include-journal)
  "Build optional pagination for BASE-PATH, QUERY, and PAGE.
MORE indicates that a following page exists.  Optional TAG, SEQ-PREFIX,
and INCLUDE-JOURNAL preserve active filters."
  (let ((pages (delq nil (list (when (> page 1) (cons (1- page) "Previous"))
                               (when more (cons (1+ page) "Next"))))))
    (when pages
      `(nav ((aria-label . "Result pages"))
            ,@(mapcar (lambda (entry)
                        (let ((params (delq nil
                                            (list (cons "q" query)
                                                  (when tag (cons "tag" tag))
                                                  (when seq-prefix (cons "prefix" seq-prefix))
                                                  (when include-journal
                                                    (cons "includeJournal" include-journal))
                                                  (cons "page" (number-to-string (car entry)))))))
                          `(a ((href . ,(concat base-path "?"
                                                (denote-web-text--query-string params))))
                              ,(cdr entry))))
                      pages)))))

(defun denote-web-text--search-form (action query &optional tag seq-prefix include-journal)
  "Build a search form targeting ACTION with QUERY.
Preserve optional hidden TAG, SEQ-PREFIX, and INCLUDE-JOURNAL filters."
  `(form ((action . ,action) (method . "get") (role . "search"))
         ,@(when tag `((input ((type . "hidden") (name . "tag") (value . ,tag)))))
         ,@(when seq-prefix `((input ((type . "hidden") (name . "prefix") (value . ,seq-prefix)))))
         ,@(when include-journal
             `((input ((type . "hidden") (name . "includeJournal")
                       (value . ,include-journal)))))
         (input ((id . "webx-search") (type . "search") (name . "q")
                 (aria-label . "Search") (placeholder . "Search…")
                 (value . ,query)))
         (button ((type . "submit")) "Search")))

(defun denote-web-text--filter-notes (query tag seq-prefix &optional silo-id include-journal)
  "Return sorted indexed notes matching QUERY, TAG, and SEQ-PREFIX.
Optional SILO-ID and INCLUDE-JOURNAL scope the note set."
  (let ((needle (downcase (or query ""))))
    (seq-sort-by
     (lambda (note) (concat (or (plist-get note :title) "")
                            "\0" (plist-get note :id)))
     #'string-lessp
     (seq-filter
      (lambda (note)
        (and (or (null tag) (member tag (plist-get note :tags)))
             (or (null seq-prefix)
                 (denote-web-index-prefix-p seq-prefix (plist-get note :sequence)))
             (or (string-empty-p needle)
                 (string-search
                  needle
                  (downcase (concat (or (plist-get note :title) "") " "
                                    (or (plist-get note :sequence) "") " "
                                    (mapconcat #'identity
                                               (plist-get note :tags) " ")))))))
      (denote-web-index-notes silo-id include-journal)))))

(defun denote-web-text--render-list (request &optional route-tag)
  "Render a bounded, filterable note list for REQUEST.
When ROUTE-TAG is non-nil, render as the `/tags/:tag' listing page."
  (let* ((prefix (webx-request-prefix request))
         (silo (denote-web-text--request-silo request)))
    (if (null silo)
        (webx-error 404 "Unknown or unavailable silo")
      (let* ((silo-id (plist-get silo :id))
             (silo-base (denote-web-silo-base-path silo-id prefix))
             (include-journal (denote-web-text--include-journal-p request))
             (journal-param (denote-web-text--journal-query-explicit-p request))
             (query (or (webx-request-query-param request "q") ""))
             (tag-param (or route-tag (webx-request-query-param request "tag")))
             (tag (when (and (stringp tag-param) (not (string-empty-p tag-param))) tag-param))
             (seq-param (webx-request-query-param request "prefix"))
             (seq-prefix (when (and (stringp seq-param) (not (string-empty-p seq-param))) seq-param))
             (page-text (or (webx-request-query-param request "page") "1")))
        (unless (string-match-p "\\`[1-9][0-9]*\\'" page-text)
          (user-error "Page must be a positive integer"))
        (let* ((page (string-to-number page-text))
               (notes (denote-web-text--filter-notes
                       query tag seq-prefix silo-id include-journal))
               (count (length notes))
               (start (min count (* (1- page) 100)))
               (end (min count (+ start 100)))
               (slice (seq-subseq notes start end))
               (total-pages (max 1 (ceiling count 100.0)))
               (shown (length slice))
               (page-summary (if (zerop count)
                                 "0 notes; page 1 of 1"
                               (format "%d notes on this page (%d total; page %d of %d)"
                                       shown count page total-pages)))
               (base-path (if route-tag
                              (concat silo-base "/tags/" (url-hexify-string route-tag))
                            (concat silo-base "/browse")))
               (title (cond
                       ((and tag seq-prefix) (format "Tag: %s · Sequence: %s" tag seq-prefix))
                       (tag (concat "Tag: " tag))
                       (seq-prefix (concat "Sequence: " seq-prefix))
                       (t "Denote notes")))
               (empty-message (cond
                               (tag (format "No notes tagged \"%s\"." tag))
                               (seq-prefix (format "No notes under sequence \"%s\"." seq-prefix))
                               (t "No matching notes.")))
               (toggle-params (delq nil
                                    (list (when (not (string-empty-p query))
                                            (cons "q" query))
                                          (when (and (not route-tag) tag)
                                            (cons "tag" tag))
                                          (when seq-prefix
                                            (cons "prefix" seq-prefix))
                                          (cons "includeJournal"
                                                (if include-journal "0" "1"))))))
          (webx-html
           (denote-web-text--page
            title prefix
            (delq nil
                  (list
                   (when (or route-tag tag seq-prefix)
                     `(p nil (a ((href . ,(concat silo-base "/browse"))) "All notes")
                         " | " (a ((href . ,(concat silo-base "/tags"))) "All tags")))
                   (when denote-web-enable-journal
                     `(p ((class . "denote-journal-toggle"))
                         (a ((href . ,(concat base-path "?"
                                              (denote-web-text--query-string toggle-params))))
                            ,(if include-journal "Hide journal" "Include journal"))
                         " | "
                         (a ((href . ,(concat silo-base "/journal/browse")))
                            "Browse journal")))
                   (denote-web-text--search-form
                    base-path query (unless route-tag tag) seq-prefix journal-param)
                   `(p nil ,page-summary)
                   (denote-web-text--results slice prefix empty-message silo-base)
                   (denote-web-text--pagination
                    base-path query page (< end count)
                    (unless route-tag tag) seq-prefix journal-param)))
            silo-id)))))))

(defun denote-web-text-browse (request)
  "Render a bounded, searchable note list for REQUEST."
  (denote-web-text--render-list request))

(defun denote-web-text-tag (request)
  "Render a note listing filtered by the `:tag' route parameter in REQUEST."
  (let ((tag (webx-request-param request "tag")))
    (if (or (null tag) (string-empty-p tag))
        (webx-error 400 "Missing tag")
      (denote-web-text--render-list request tag))))

(defun denote-web-text-tags (request)
  "Render a plain index of all tags and their note counts for REQUEST."
  (let* ((prefix (webx-request-prefix request))
         (silo (denote-web-text--request-silo request)))
    (if (null silo)
        (webx-error 404 "Unknown or unavailable silo")
      (let* ((silo-id (plist-get silo :id))
             (silo-base (denote-web-silo-base-path silo-id prefix))
             (include-journal (denote-web-text--include-journal-p request))
             (counts (make-hash-table :test #'equal)))
        (seq-do (lambda (note)
                  (seq-do (lambda (tag)
                            (setf (map-elt counts tag)
                                  (1+ (or (map-elt counts tag) 0))))
                          (delete-dups (copy-sequence (plist-get note :tags)))))
                (denote-web-index-notes silo-id include-journal))
        (let ((tags (sort (map-keys counts) #'string-lessp)))
          (webx-html
           (denote-web-text--page
            "Tags" prefix
            (list
             `(p nil (a ((href . ,(concat silo-base "/browse"))) "All notes"))
             (if (null tags)
                 `(p ((class . "webx-empty") (role . "status")) "No tags found.")
               `(ul ((class . "webx-results"))
                    ,@(seq-map
                       (lambda (tag)
                         `(li nil
                              ,(denote-web-text--tag-link silo-base tag)
                              ,(format " (%d)" (map-elt counts tag))))
                       tags))))
            silo-id)))))))

(defun denote-web-text--journal-month-label (year month)
  "Format integer YEAR and MONTH as a readable heading label."
  (format "%s %04d" (calendar-month-name month) year))

(defun denote-web-text-journal (request)
  "Render a reverse-chronological journal browse page for REQUEST."
  (cond
   ((not denote-web-enable-journal)
    (webx-error 404 "Journal is disabled"))
   (t
    (let ((silo (denote-web-text--request-silo request))
          (prefix (webx-request-prefix request)))
      (if (null silo)
          (webx-error 404 "Unknown or unavailable silo")
        (let* ((silo-id (plist-get silo :id))
               (silo-base (denote-web-silo-base-path silo-id prefix))
               (entries (seq-filter
                         (lambda (note) (plist-get note :is-journal))
                         (denote-web-index-notes silo-id t)))
               (months (denote-web-journal-months entries))
               (groups (denote-web-journal-group entries))
               (count (length entries)))
          (webx-html
           (denote-web-text--page
            "Journal" prefix
            (delq nil
                  (append
                   (list `(p nil (a ((href . ,(concat silo-base "/browse"))) "All notes"))
                         `(p nil ,(format "%d journal %s" count
                                          (if (= count 1) "entry" "entries"))))
                   (when months
                     (list `(nav ((class . "denote-journal-months")
                                  (aria-label . "Journal months"))
                                 ,@(denote-web-text--interleave
                                    " | "
                                    (seq-map
                                     (lambda (m)
                                       (let ((key (plist-get m :key))
                                             (mcount (plist-get m :count)))
                                         `(a ((href . ,(concat "#month-" key)))
                                             ,(format "%s (%d)" key mcount))))
                                     months)))))
                   (if (null groups)
                       (list `(p ((class . "webx-empty") (role . "status"))
                                 "No journal entries."))
                     (seq-map
                      (lambda (year-group)
                        (let ((year (plist-get year-group :year)))
                          `(section ((class . "denote-journal-year"))
                                    (h2 nil ,(number-to-string year))
                                    ,@(seq-map
                                       (lambda (month-group)
                                         (let ((month (plist-get month-group :month))
                                               (key (plist-get month-group :key))
                                               (items (plist-get month-group :entries)))
                                           `(section ((id . ,(concat "month-" key))
                                                      (class . "denote-journal-month"))
                                                     (h3 nil ,(denote-web-text--journal-month-label
                                                               year month))
                                                     (ul ((class . "webx-results"))
                                                         ,@(seq-map
                                                            (lambda (entry)
                                                              (let* ((eid (plist-get entry :id))
                                                                     (date (or (plist-get entry :journal-date) ""))
                                                                     (title (or (plist-get entry :title) eid))
                                                                     (meta (denote-web-text--note-meta
                                                                            entry prefix silo-base)))
                                                                `(li nil
                                                                     ,@(unless (string-empty-p date)
                                                                         (list (concat date " — ")))
                                                                     (a ((href . ,(concat prefix "/read/"
                                                                                          (url-hexify-string eid))))
                                                                        ,title)
                                                                     ,@(when meta (list meta)))))
                                                            items)))))
                                       (plist-get year-group :months)))))
                      groups))))
            silo-id))))))))

(defun denote-web-text--journal-neighbors-nav (note prefix silo-base)
  "Build previous/next journal navigation for NOTE under PREFIX and SILO-BASE."
  (when (and denote-web-enable-journal (plist-get note :is-journal))
    (let* ((id (plist-get note :id))
           (silo-id (or (plist-get note :silo) denote-web-silo-default-id))
           (entries (seq-filter
                     (lambda (entry) (plist-get entry :is-journal))
                     (denote-web-index-notes silo-id t)))
           (neighbors (denote-web-journal-neighbors entries id))
           (prev (plist-get neighbors :prev))
           (next (plist-get neighbors :next))
           (parts (delq nil
                        (list (when prev
                                `(a ((href . ,(concat prefix "/read/"
                                                      (url-hexify-string (plist-get prev :id)))))
                                    ,(concat "← Previous: "
                                             (or (plist-get prev :journal-date)
                                                 (plist-get prev :title)))))
                              `(a ((href . ,(concat silo-base "/journal/browse")))
                                  "Journal index")
                              (when next
                                `(a ((href . ,(concat prefix "/read/"
                                                      (url-hexify-string (plist-get next :id)))))
                                    ,(concat "Next: "
                                             (or (plist-get next :journal-date)
                                                 (plist-get next :title))
                                             " →")))))))
      `(nav ((class . "denote-journal-nav") (aria-label . "Journal navigation"))
            ,@(denote-web-text--interleave " | " parts)))))

(defun denote-web-text--series (series current-id prefix)
  "Build a series navigation section for SERIES highlighting CURRENT-ID."
  (when series
    `(section ((class . "denote-series") (aria-label . "Series"))
              (h2 nil "Series")
              (ol nil
                  ,@(seq-map
                     (lambda (entry)
                       (let* ((eid (plist-get entry :id))
                              (seq (or (plist-get entry :sequence) ""))
                              (title (or (plist-get entry :title) eid))
                              (label (if (string-empty-p seq)
                                         title
                                       (concat seq " " title))))
                         (if (equal eid current-id)
                             `(li nil (span ((aria-current . "page")) ,label))
                           `(li nil
                                (a ((href . ,(concat prefix "/read/"
                                                     (url-hexify-string eid))))
                                   ,label)))))
                     series)))))

(defun denote-web-text-note (request)
  "Render the note identified by REQUEST as a standalone reading page."
  (let* ((id (webx-request-param request "id"))
         (prefix (webx-request-prefix request))
         (note (denote-web-index-get id)))
    (if (not note)
        (webx-error 404 "Unknown note")
      (let* ((silo-id (or (plist-get note :silo) denote-web-silo-default-id))
             (silo-base (denote-web-silo-base-path silo-id prefix))
             (html (denote-web-render-note id prefix))
             (frontmatter (denote-web-render-frontmatter id))
             (series (unless (eq denote-web-show-series 'never)
                       (denote-web-render-series id)))
             (meta (denote-web-text--note-meta note prefix silo-base))
             (journal-nav (denote-web-text--journal-neighbors-nav note prefix silo-base))
             (document (with-temp-buffer
                         (insert html)
                         (libxml-parse-html-region (point-min) (point-max))))
             (body (car (dom-by-tag document 'body))))
        (dolist (anchor (dom-by-tag document 'a))
          (let ((href (dom-attr anchor 'href))
                (base (concat prefix "/n/")))
            (when (and href (string-prefix-p base href))
              (dom-set-attribute anchor 'href
                                 (concat prefix "/read/" (substring href (length base)))))))
        (webx-html
         (denote-web-text--page
          (plist-get note :title) prefix
          (append (list `(p nil (a ((href . ,(concat silo-base "/browse"))) "All notes")))
                  (when meta (list meta))
                  (when journal-nav (list journal-nav))
                  (when frontmatter
                    (list (webx-dom-disclosure
                           (concat "Front matter · " (upcase (plist-get frontmatter :format)))
                           `(pre nil ,(plist-get frontmatter :source)) :open t)))
                  (dom-children body)
                  (when journal-nav (list journal-nav))
                  (when series (list (denote-web-text--series series id prefix))))
          silo-id))))))

(provide 'denote-web-text)
;;; denote-web-text.el ends here
