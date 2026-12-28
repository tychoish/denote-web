;;; test-denote-web-text.el --- Text interface contracts -*- lexical-binding: t; -*-
;;; Commentary:
;; Warm-index search, pagination and read-only note rendering.
;;; Code:
(require 'ert)
(require 'cl-lib)
(add-to-list 'load-path
             (expand-file-name ".." (file-name-directory (or load-file-name buffer-file-name))))
(require 'denote-web)

(ert-deftest denote-web-text-search-and-pagination ()
  (let ((denote-web-index--ids (make-hash-table :test #'equal)))
    (dotimes (i 101)
      (let ((id (format "%03d" i)))
        (setf (map-elt denote-web-index--ids id)
              (list :id id :title (concat "Note " id) :tags '("work")))))
    (let* ((response (denote-web-text-browse
                      (webx-request-create :prefix "/notes")))
           (html (webx-response-body response)))
      (should (string-search "100 notes on this page (101 total; page 1 of 2)" html))
      (should (string-search "class=\"denote-meta\"" html))
      (should-not (string-search "<label for=\"webx-search\"" html))
      (should (string-search "aria-label=\"Search\"" html))
      (should (string-search "/notes/browse?q=&amp;page=2" html))
      (should (string-search "/notes/read/000" html))
      (should-not (string-search "/notes/read/100" html)))
    (let ((html (webx-response-body
                 (denote-web-text-browse
                  (webx-request-create :prefix "/notes"
                                       :query '(("q" . "Note 100")))))))
      (should (string-search "/notes/read/100" html))
      (should-not (string-search "/notes/read/000" html))
      (should-not (string-search "<nil" html)))
    (should-error (denote-web-text-browse
                   (webx-request-create :query '(("page" . "-1"))))
                  :type 'user-error)))

(ert-deftest denote-web-text-note-links ()
  (cl-letf (((symbol-function 'denote-web-index-get)
             (lambda (_id) '(:title "A note" :sequence "7a" :tags ("emacs" "org"))))
            ((symbol-function 'denote-web-render-note)
             (lambda (_id _prefix) "<p>Readable <a href=\"/notes/n/other#part\">Other</a></p>"))
            ((symbol-function 'denote-web-render-frontmatter)
             (lambda (_id) nil)))
    (let ((html (webx-response-body
                 (denote-web-text-note
                  (webx-request-create :prefix "/notes" :params '(("id" . "one")))))))
      (should (string-search "Readable" html))
      (should (string-search "/notes/read/other#part" html))
      (should (string-search "/notes/tags/emacs" html))
      (should (string-search "/notes/tags/org" html))
      (should (string-search "/notes/browse?prefix=7a" html))
      (should-not (string-search "<script" html)))))

(ert-deftest denote-web-text-tag-and-prefix-filtering ()
  (let ((denote-web-index--ids (make-hash-table :test #'equal)))
    (setf (map-elt denote-web-index--ids "001")
          '(:id "001" :title "Alpha" :sequence "7a" :tags ("work" "emacs")))
    (setf (map-elt denote-web-index--ids "002")
          '(:id "002" :title "Beta" :sequence "7a1" :tags ("personal")))
    (setf (map-elt denote-web-index--ids "003")
          '(:id "003" :title "Gamma" :sequence "7a10" :tags ("work")))
    ;; /browse?tag=work
    (let ((html (webx-response-body
                 (denote-web-text-browse
                  (webx-request-create :prefix "/notes"
                                       :query '(("tag" . "work")))))))
      (should (string-search "Alpha" html))
      (should (string-search "Gamma" html))
      (should-not (string-search "Beta" html))
      (should (string-search "/notes/tags/work" html))
      (should (string-search "/notes/tags/emacs" html))
      (should (string-search "/notes/browse?prefix=7a" html)))
    ;; /browse?prefix=7a1 must match component prefix 7a1, not 7a10
    (let ((html (webx-response-body
                 (denote-web-text-browse
                  (webx-request-create :prefix "/notes"
                                       :query '(("prefix" . "7a1")))))))
      (should (string-search "Beta" html))
      (should-not (string-search "Alpha" html))
      (should-not (string-search "Gamma" html)))
    ;; /tags/:tag route
    (let ((html (webx-response-body
                 (denote-web-text-test--dispatch-tag "emacs"))))
      (should (string-search "Tag: emacs" html))
      (should (string-search "Alpha" html))
      (should-not (string-search "Beta" html))
      (should (string-search "/notes/browse" html)))
    ;; Empty tag listing
    (let ((html (webx-response-body
                 (denote-web-text-tag
                  (webx-request-create :prefix "/notes"
                                       :params '(("tag" . "nonexistent")))))))
      (should (string-search "Tag: nonexistent" html))
      (should (string-search "No notes tagged" html))
      (should (string-search "/notes/browse" html)))
    ;; /tags index page
    (let ((html (webx-response-body
                 (denote-web-text-tags
                  (webx-request-create :prefix "/notes")))))
      (should (string-search "/notes/tags/work" html))
      (should (string-search "/notes/tags/emacs" html))
      (should (string-search "(2)" html)))))

(defun denote-web-text-test--dispatch-tag (tag)
  "Dispatch GET /tags/TAG through `denote-web-routes'."
  (webx-dispatch (denote-web-routes)
                 (webx-request-create :method 'GET
                                      :path (concat "/tags/" tag)
                                      :prefix "/notes")))

(provide 'test-denote-web-text)
;;; test-denote-web-text.el ends here
