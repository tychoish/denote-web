;;; denote-web-text.el --- Server-rendered note browsing -*- lexical-binding: t; -*-
;;; Commentary:
;; Read-only HTML search and note pages usable without JavaScript or CSS.
;;; Code:
(require 'denote-web-render)
(require 'webx-dom)
(require 'denote-web-ui)
(require 'url-util)

(defun denote-web-text--page (title prefix children)
  "Build a plain manual-style page with TITLE, PREFIX and CHILDREN."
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
              ("pre,table" (max-width . "100%") (overflow-x . "auto"))
              (img (max-width . "100%"))
              (main (overflow-wrap . "anywhere"))))
   :body (append
          (list `(nav ((aria-label . "Manual navigation"))
                      "File: Denote, Node: " ,title ", Up: "
                      (a ((href . ,(concat prefix "/browse"))) "Index")
                      " | " (a ((href . ,(concat prefix "/"))) "Application"))
                '(hr nil) `(h1 nil ,title))
          children)))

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

(defun denote-web-text--note-meta (note prefix)
  "Build a metadata paragraph with linked sequence and tags for NOTE under PREFIX."
  (let* ((seq (plist-get note :sequence))
         (has-seq (and (stringp seq) (not (string-empty-p seq))))
         (tags (plist-get note :tags))
         (path (plist-get note :path))
         (filename (when (and (stringp path) (not (string-empty-p path)))
                     (file-name-nondirectory path)))
         (parts (delq nil
                      (list (when has-seq
                              (cons "seq: " (list (denote-web-text--seq-link prefix seq))))
                            (when tags
                              (cons "tags: "
                                    (denote-web-text--interleave
                                     ", "
                                     (seq-map (lambda (tag) (denote-web-text--tag-link prefix tag))
                                              tags))))
                            (when filename
                              (list (denote-web-text--src-link prefix filename)))))))
    (when parts
      `(div ((class . "denote-meta"))
            ,@(denote-web-text--interleave
               " · "
               (seq-map (lambda (part) (cons 'span (cons nil part))) parts))))))

(defun denote-web-text--results (notes prefix &optional empty-message)
  "Build a linked result list for NOTES under PREFIX.
Render EMPTY-MESSAGE when NOTES is empty."
  (if (seq-empty-p notes)
      `(p ((class . "webx-empty") (role . "status"))
          ,(or empty-message "No matching notes."))
    `(ul ((class . "webx-results"))
         ,@(seq-map
            (lambda (note)
              (let ((meta (denote-web-text--note-meta note prefix)))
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

(defun denote-web-text--pagination (base-path query page more &optional tag seq-prefix)
  "Build optional pagination for BASE-PATH, QUERY and PAGE.
MORE indicates that a following page exists.
Optional TAG and SEQ-PREFIX preserve active filters."
  (let ((pages (delq nil (list (when (> page 1) (cons (1- page) "Previous"))
                               (when more (cons (1+ page) "Next"))))))
    (when pages
      `(nav ((aria-label . "Result pages"))
            ,@(mapcar (lambda (entry)
                        (let ((params (delq nil
                                            (list (cons "q" query)
                                                  (when tag (cons "tag" tag))
                                                  (when seq-prefix (cons "prefix" seq-prefix))
                                                  (cons "page" (number-to-string (car entry)))))))
                          `(a ((href . ,(concat base-path "?"
                                                (denote-web-text--query-string params))))
                              ,(cdr entry))))
                      pages)))))

(defun denote-web-text--search-form (action query &optional tag seq-prefix)
  "Build a search form targeting ACTION with QUERY.
Preserve optional hidden TAG and SEQ-PREFIX filters."
  `(form ((action . ,action) (method . "get") (role . "search"))
         ,@(when tag `((input ((type . "hidden") (name . "tag") (value . ,tag)))))
         ,@(when seq-prefix `((input ((type . "hidden") (name . "prefix") (value . ,seq-prefix)))))
         (input ((id . "webx-search") (type . "search") (name . "q")
                 (aria-label . "Search") (placeholder . "Search…")
                 (value . ,query)))
         (button ((type . "submit")) "Search")))

(defun denote-web-text--filter-notes (query tag seq-prefix)
  "Return sorted indexed notes matching QUERY, TAG, and SEQ-PREFIX."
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
      (map-values denote-web-index--ids)))))

(defun denote-web-text--render-list (request &optional route-tag)
  "Render a bounded, filterable note list for REQUEST.
When ROUTE-TAG is non-nil, render as the `/tags/:tag' listing page."
  (let* ((prefix (webx-request-prefix request))
         (query (or (webx-request-query-param request "q") ""))
         (tag-param (or route-tag (webx-request-query-param request "tag")))
         (tag (when (and (stringp tag-param) (not (string-empty-p tag-param))) tag-param))
         (seq-param (webx-request-query-param request "prefix"))
         (seq-prefix (when (and (stringp seq-param) (not (string-empty-p seq-param))) seq-param))
         (page-text (or (webx-request-query-param request "page") "1")))
    (unless (string-match-p "\\`[1-9][0-9]*\\'" page-text)
      (user-error "Page must be a positive integer"))
    (let* ((page (string-to-number page-text))
           (notes (denote-web-text--filter-notes query tag seq-prefix))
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
                          (concat prefix "/tags/" (url-hexify-string route-tag))
                        (concat prefix "/browse")))
           (title (cond
                   ((and tag seq-prefix) (format "Tag: %s · Sequence: %s" tag seq-prefix))
                   (tag (concat "Tag: " tag))
                   (seq-prefix (concat "Sequence: " seq-prefix))
                   (t "Denote notes")))
           (empty-message (cond
                           (tag (format "No notes tagged \"%s\"." tag))
                           (seq-prefix (format "No notes under sequence \"%s\"." seq-prefix))
                           (t "No matching notes."))))
      (webx-html
       (denote-web-text--page
        title prefix
        (delq nil
              (list
               (when (or route-tag tag seq-prefix)
                 `(p nil (a ((href . ,(concat prefix "/browse"))) "All notes")
                     " | " (a ((href . ,(concat prefix "/tags"))) "All tags")))
               (denote-web-text--search-form
                base-path query (unless route-tag tag) seq-prefix)
               `(p nil ,page-summary)
               (denote-web-text--results slice prefix empty-message)
               (denote-web-text--pagination
                base-path query page (< end count) (unless route-tag tag) seq-prefix))))))))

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
  (let ((prefix (webx-request-prefix request))
        (counts (make-hash-table :test #'equal)))
    (seq-do (lambda (note)
              (seq-do (lambda (tag)
                        (setf (map-elt counts tag)
                              (1+ (or (map-elt counts tag) 0))))
                      (delete-dups (copy-sequence (plist-get note :tags)))))
            (map-values denote-web-index--ids))
    (let ((tags (sort (map-keys counts) #'string-lessp)))
      (webx-html
       (denote-web-text--page
        "Tags" prefix
        (list
         `(p nil (a ((href . ,(concat prefix "/browse"))) "All notes"))
         (if (null tags)
             `(p ((class . "webx-empty") (role . "status")) "No tags found.")
           `(ul ((class . "webx-results"))
                ,@(seq-map
                   (lambda (tag)
                     `(li nil
                          ,(denote-web-text--tag-link prefix tag)
                          ,(format " (%d)" (map-elt counts tag))))
                   tags)))))))))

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
      (let* ((html (denote-web-render-note id prefix))
             (frontmatter (denote-web-render-frontmatter id))
             (series (unless (eq denote-web-show-series 'never)
                       (denote-web-render-series id)))
             (meta (denote-web-text--note-meta note prefix))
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
          (append (list `(p nil (a ((href . ,(concat prefix "/browse"))) "All notes")))
                  (when meta (list meta))
                  (when frontmatter
                    (list (webx-dom-disclosure
                           (concat "Front matter · " (upcase (plist-get frontmatter :format)))
                           `(pre nil ,(plist-get frontmatter :source)) :open t)))
                  (dom-children body)
                  (when series (list (denote-web-text--series series id prefix))))))))))

(provide 'denote-web-text)
;;; denote-web-text.el ends here
