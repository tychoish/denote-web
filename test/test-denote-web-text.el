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
      (should (string-search "101 notes; page 1" html))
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
             (lambda (_id) '(:title "A note")))
            ((symbol-function 'denote-web-render-note)
             (lambda (_id _prefix) "<p>Readable <a href=\"/notes/n/other#part\">Other</a></p>")))
    (let ((html (webx-response-body
                 (denote-web-text-note
                  (webx-request-create :prefix "/notes" :params '(("id" . "one")))))))
      (should (string-search "Readable" html))
      (should (string-search "/notes/read/other#part" html))
      (should-not (string-search "<script" html)))))

(provide 'test-denote-web-text)
;;; test-denote-web-text.el ends here
