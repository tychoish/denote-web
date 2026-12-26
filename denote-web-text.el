;;; denote-web-text.el --- Server-rendered note browsing -*- lexical-binding: t; -*-
;;; Commentary:
;; Read-only HTML search and note pages usable without JavaScript or CSS.
;;; Code:
(require 'denote-web-render)
(require 'webx-dom)
(require 'url-util)

(defun denote-web-text--pagination (prefix query page more)
  "Build optional pagination for PREFIX, QUERY and PAGE.
MORE indicates that a following page exists."
  (let ((pages (delq nil (list (when (> page 1) (cons (1- page) "Previous"))
                               (when more (cons (1+ page) "Next"))))))
    (when pages
      `(nav ((aria-label . "Result pages"))
            ,@(mapcar (lambda (entry)
                        `(a ((href . ,(format "%s/browse?q=%s&page=%d"
                                              prefix (url-hexify-string query)
                                              (car entry))))
                            ,(cdr entry)))
                      pages)))))

(defun denote-web-text-browse (request)
  "Render a bounded, searchable note list for REQUEST."
  (let* ((prefix (webx-request-prefix request))
         (query (or (webx-request-query-param request "q") ""))
         (page-text (or (webx-request-query-param request "page") "1")))
    (unless (string-match-p "\\`[1-9][0-9]*\\'" page-text)
      (user-error "Page must be a positive integer"))
    (let* ((page (string-to-number page-text))
           (notes (seq-sort-by
                   (lambda (note) (concat (or (plist-get note :title) "")
                                          "\0" (plist-get note :id)))
                   #'string-lessp
                   (seq-filter
                    (lambda (note)
                      (string-search
                       (downcase query)
                       (downcase (concat (plist-get note :title) " "
                                         (mapconcat #'identity
                                                    (plist-get note :tags) " ")))))
                    (map-values denote-web-index--ids))))
           (count (length notes))
           (start (min count (* (1- page) 100)))
           (end (min count (+ start 100)))
           (items (seq-map
                   (lambda (note)
                     (list :title (plist-get note :title)
                           :href (concat prefix "/read/"
                                         (url-hexify-string (plist-get note :id)))
                           :description (when (plist-get note :tags)
                                          (mapconcat #'identity
                                                     (plist-get note :tags) ", "))))
                   (seq-subseq notes start end))))
      (webx-html
       (webx-dom-page
        :title "Denote notes" :header (webx-dom-header "Denote notes")
        :body (delq nil
                    (list
                     `(p nil (a ((href . ,(concat prefix "/"))) "Enhanced interface"))
                     (webx-dom-search (concat prefix "/browse") :query query)
                     `(p nil ,(format "%d notes; page %d" count page))
                     (webx-dom-results items)
                     (denote-web-text--pagination prefix query page (< end count)))))))))

(defun denote-web-text-note (request)
  "Render the note identified by REQUEST as a standalone reading page."
  (let* ((id (webx-request-param request "id"))
         (prefix (webx-request-prefix request))
         (note (denote-web-index-get id)))
    (if (not note)
        (webx-error 404 "Unknown note")
      (let* ((html (denote-web-render-note id prefix))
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
         (webx-dom-page
          :title (plist-get note :title)
          :header (webx-dom-header (plist-get note :title))
          :body (cons `(p nil (a ((href . ,(concat prefix "/browse"))) "All notes"))
                      (dom-children body))))))))

(provide 'denote-web-text)
;;; denote-web-text.el ends here
