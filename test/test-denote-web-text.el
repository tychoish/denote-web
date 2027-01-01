;;; test-denote-web-text.el --- Text interface contracts -*- lexical-binding: t; -*-
;;; Commentary:
;; Warm-index search, pagination and read-only note rendering.
;;; Code:
(require 'ert)
(require 'cl-lib)
(require 'denote-web)

(ert-deftest denote-web-text-search-and-pagination ()
  (let ((directory (make-temp-file "denote-web-text-page-" t))
        (denote-web-index--ids (make-hash-table :test #'equal)))
    (unwind-protect
        (let ((denote-directory directory))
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
                        :type 'user-error))
      (delete-directory directory t))))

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
  (let ((directory (make-temp-file "denote-web-text-filter-" t))
        (denote-web-index--ids (make-hash-table :test #'equal)))
    (unwind-protect
        (let ((denote-directory directory))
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
            (should (string-search "(2)" html))))
      (delete-directory directory t))))

(defun denote-web-text-test--dispatch-tag (tag)
  "Dispatch GET /tags/TAG through `denote-web-routes'."
  (webx-dispatch (denote-web-routes)
                 (webx-request-create :method 'GET
                                      :path (concat "/tags/" tag)
                                      :prefix "/notes")))

(ert-deftest denote-web-text-silos-and-journal ()
  (let* ((root (make-temp-file "dw-text-sj-" t))
         (primary (expand-file-name "primary/" root))
         (work (expand-file-name "work/" root))
         (jdir (expand-file-name "journal/" primary))
         (denote-directory primary)
         (denote-web-enable-silos nil)
         (denote-web-silo-directories (list work))
         (denote-web-enable-journal nil)
         (denote-web-include-journal nil)
         (denote-web-journal-directory nil)
         (denote-web-journal-keywords nil)
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-index--sequences (make-hash-table :test #'equal))
         (denote-web-index--silo-sequences (make-hash-table :test #'equal))
         (denote-web-index--paths (make-hash-table :test #'equal)))
    (unwind-protect
        (progn
          (make-directory jdir t)
          (make-directory work t)
          (write-region "#+title: Primary Alpha\nbody\n" nil
                        (expand-file-name "20260701T100000==7a--primary-alpha__notes.org" primary)
                        nil 'silent)
          (write-region "#+title: July Entry\nbody\n" nil
                        (expand-file-name "20260702T090000--july-entry__journal.org" jdir)
                        nil 'silent)
          (write-region "#+title: Aug Entry\nbody\n" nil
                        (expand-file-name "20260803T090000--aug-entry__journal.org" jdir)
                        nil 'silent)
          (write-region "#+title: Work Beta\nbody\n" nil
                        (expand-file-name "20260704T100000==7a--work-beta__work.org" work)
                        nil 'silent)
          ;; Default off: /journal/browse and /s/work/browse return 404, no silo nav.
          (denote-web-index-build)
          (should (= 404 (webx-response-status
                          (webx-dispatch
                           (denote-web-routes)
                           (webx-request-create :method 'GET :path "/journal/browse"
                                                :prefix "/notes")))))
          (should (= 404 (webx-response-status
                          (webx-dispatch
                           (denote-web-routes)
                           (webx-request-create :method 'GET :path "/s/work/browse"
                                                :prefix "/notes")))))
          (let ((html (webx-response-body
                       (denote-web-text-browse
                        (webx-request-create :prefix "/notes")))))
            (should-not (string-search "class=\"denote-silo-nav\"" html))
            (should-not (string-search "/notes/journal/browse" html))
            (should (string-search "July Entry" html))
            (should (string-search "denote-unlinked-ref" html)))
          ;; Enable silos and journal.
          (setq denote-web-enable-silos t
                denote-web-enable-journal t
                denote-web-include-journal nil)
          (denote-web-index-build)
          ;; /browse excludes unsequenced journal notes by default and renders silo nav.
          (let ((html (webx-response-body
                       (denote-web-text-browse
                        (webx-request-create :prefix "/notes")))))
            (should (string-search "class=\"denote-silo-nav\"" html))
            (should (string-search "/notes/s/work/browse" html))
            (should (string-search "/notes/journal/browse" html))
            (should (string-search "Primary Alpha" html))
            (should-not (string-search "July Entry" html))
            (should-not (string-search "Work Beta" html)))
          ;; ?includeJournal=1 includes unsequenced journal notes.
          (let ((html (webx-response-body
                       (denote-web-text-browse
                        (webx-request-create :prefix "/notes"
                                             :query '(("includeJournal" . "1")))))))
            (should (string-search "Primary Alpha" html))
            (should (string-search "July Entry" html))
            (should (string-search "Aug Entry" html)))
          ;; /s/work/browse keeps reading links canonical at /read/:id.
          (let ((html (webx-response-body
                       (webx-dispatch
                        (denote-web-routes)
                        (webx-request-create :method 'GET :path "/s/work/browse"
                                             :prefix "/notes")))))
            (should (string-search "Work Beta" html))
            (should (string-search "/notes/read/20260704T100000" html))
            (should-not (string-search "/s/work/read/" html))
            (should-not (string-search "Primary Alpha" html))
            (should (string-search "/notes/s/work/tags/work" html)))
          ;; /s/work/tags and /s/work/tags/work scope to work silo.
          (let ((html (webx-response-body
                       (webx-dispatch
                        (denote-web-routes)
                        (webx-request-create :method 'GET :path "/s/work/tags"
                                             :prefix "/notes")))))
            (should (string-search "/notes/s/work/tags/work" html))
            (should-not (string-search "/notes/s/work/tags/notes" html)))
          (let ((html (webx-response-body
                       (webx-dispatch
                        (denote-web-routes)
                        (webx-request-create :method 'GET :path "/s/work/tags/work"
                                             :prefix "/notes")))))
            (should (string-search "Work Beta" html))
            (should (string-search "/notes/read/20260704T100000" html)))
          ;; /journal/browse renders reverse-chronological year/month groups and anchors.
          (let ((html (webx-response-body
                       (webx-dispatch
                        (denote-web-routes)
                        (webx-request-create :method 'GET :path "/journal/browse"
                                             :prefix "/notes")))))
            (should (string-search "id=\"month-2026-08\"" html))
            (should (string-search "id=\"month-2026-07\"" html))
            (should (string-search "href=\"#month-2026-08\"" html))
            (should (string-search "August 2026" html))
            (should (string-search "July 2026" html))
            (should (< (string-search "Aug Entry" html)
                       (string-search "July Entry" html))))
          ;; Prev/Next journal links on /read/:id.
          (let ((html (webx-response-body
                       (webx-dispatch
                        (denote-web-routes)
                        (webx-request-create :method 'GET :path "/read/20260702T090000"
                                             :prefix "/notes")))))
            (should (string-search "denote-journal-nav" html))
            (should (string-search "/notes/read/20260803T090000" html))
            (should (string-search "Next: 2026-08-03" html)))
          (let ((html (webx-response-body
                       (webx-dispatch
                        (denote-web-routes)
                        (webx-request-create :method 'GET :path "/read/20260803T090000"
                                             :prefix "/notes")))))
            (should (string-search "/notes/read/20260702T090000" html))
            (should (string-search "Previous: 2026-07-02" html))))
      (delete-directory root t))))

(provide 'test-denote-web-text)
;;; test-denote-web-text.el ends here
