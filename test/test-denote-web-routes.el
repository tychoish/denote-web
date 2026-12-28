;;; test-denote-web-routes.el --- Mounted route tests -*- lexical-binding: t; -*-
;;; Commentary:
;; Temporary files and a private registry isolate application state.
;;; Code:
(require 'ert)
(require 'denote-web)

(ert-deftest denote-web-routes-canonical-json-and-missing-note ()
  (let ((denote-web-index--ids (make-hash-table :test #'equal))
        (denote-web-index--sequences (make-hash-table :test #'equal)))
    (setf (map-elt denote-web-index--ids "20261226T090000")
          '(:id "20261226T090000" :title "Test" :sequence "7a" :tags ("work")))
    (setf (map-elt denote-web-index--sequences "7a") '("20261226T090000"))
    (let ((redirect (webx-dispatch
                     (denote-web-routes)
                     (webx-request-create :method 'GET :path "/seq/7a" :prefix "/notes"))))
      (should (= 302 (webx-response-status redirect)))
      (should (equal "/notes/n/20261226T090000"
                     (cdr (assoc "Location" (webx-response-headers redirect))))))
    (should (= 404 (webx-response-status
                    (webx-dispatch (denote-web-routes)
                                   (webx-request-create :method 'GET :path "/n/missing")))))
    (let* ((response (denote-web-routes-index nil))
           (json (json-parse-string (webx-response-body response))))
      (should (= 1 (length (map-elt json "notes")))))
    (should (= 400 (webx-response-status
                    (denote-web-routes-search (webx-request-create)))))))

(ert-deftest denote-web-routes-async-literal-search ()
  (skip-unless (executable-find "rg"))
  (let* ((directory (make-temp-file "denote-web-search-" t))
         (denote-directory directory)
         (path (expand-file-name "20261226T090000--test.org" directory))
         (denote-web-index--paths (make-hash-table :test #'equal))
         (result nil)
         (request (webx-request-create :query '(("q" . "needle[")))))
    (unwind-protect
        (progn
          (write-region "A literal needle[ in text" nil path nil 'silent)
          (setf (map-elt denote-web-index--paths path) "20261226T090000")
          (setf (webx-request-state request)
                (list :webx-respond (lambda (_req response) (setq result response))))
          (should (eq :async (denote-web-routes-search request)))
          (let ((deadline (+ (float-time) 5)))
            (while (and (not result) (< (float-time) deadline))
              (accept-process-output nil 0.05)))
          (should result)
          (should (string-match-p "20261226T090000" (webx-response-body result))))
      (delete-directory directory t))))

(ert-deftest denote-web-routes-async-literal-search-with-plain-grep ()
  (skip-unless (executable-find "grep"))
  (let* ((directory (make-temp-file "denote-web-search-" t))
         (denote-directory directory)
         (path (expand-file-name "20261226T090000--test.org" directory))
         (denote-web-index--paths (make-hash-table :test #'equal))
         (result nil)
         (request (webx-request-create :query '(("q" . "needle[")))))
    (unwind-protect
        (progn
          (write-region "A literal needle[ in text" nil path nil 'silent)
          (setf (map-elt denote-web-index--paths path) "20261226T090000")
          (setf (webx-request-state request)
                (list :webx-respond (lambda (_req response) (setq result response))))
          (should (eq :async
                      (cl-letf (((symbol-function 'executable-find)
                                 (lambda (program &rest _)
                                   (and (equal program "grep") "/usr/bin/grep"))))
                        (denote-web-routes-search request))))
          (let ((deadline (+ (float-time) 5)))
            (while (and (not result) (< (float-time) deadline))
              (accept-process-output nil 0.05)))
          (should result)
          (should (string-match-p "20261226T090000" (webx-response-body result))))
      (delete-directory directory t))))

(ert-deftest denote-web-routes-async-literal-search-finds-untracked-git-files ()
  (skip-unless (executable-find "git"))
  (let* ((directory (make-temp-file "denote-web-search-" t))
         (denote-directory directory)
         (path (expand-file-name "20261226T090000--test.org" directory))
         (denote-web-index--paths (make-hash-table :test #'equal))
         (result nil)
         (request (webx-request-create :query '(("q" . "needle")))))
    (unwind-protect
        (progn
          (should (zerop (process-file "git" nil nil nil "init" "-q" directory)))
          (write-region "A needle in text" nil path nil 'silent)
          (setf (map-elt denote-web-index--paths path) "20261226T090000")
          (setf (webx-request-state request)
                (list :webx-respond (lambda (_req response) (setq result response))))
          (should (eq :async
                      (cl-letf (((symbol-function 'executable-find)
                                 (lambda (program &rest _)
                                   (and (equal program "git") "/usr/bin/git"))))
                        (denote-web-routes-search request))))
          (let ((deadline (+ (float-time) 5)))
            (while (and (not result) (< (float-time) deadline))
              (accept-process-output nil 0.05)))
          (should result)
          (should (string-match-p "20261226T090000" (webx-response-body result))))
      (delete-directory directory t))))

(ert-deftest denote-web-routes-saved-views-keep-tag-semantics ()
  (should (equal "+work" (denote-web-routes--filter-text "work")))
  (should (equal "(and +work (not +done))"
                 (denote-web-routes--filter-text '(and "work" (not "done"))))))

(ert-deftest denote-web-routes-source-serves-raw-and-blocks-traversal ()
  (let* ((directory (make-temp-file "denote-web-src-" t))
         (path (expand-file-name "20261227T100000--raw.org" directory))
         (denote-web-index--ids (make-hash-table :test #'equal)))
    (unwind-protect
        (progn
          (write-region "#+title: Raw\nBody text\n" nil path nil 'silent)
          (setf (map-elt denote-web-index--ids "20261227T100000")
                (list :id "20261227T100000" :title "Raw" :path path))
          (let ((ok (webx-dispatch
                     (denote-web-routes)
                     (webx-request-create :method 'GET
                                          :path "/src/20261227T100000--raw.org"))))
            (should (= 200 (webx-response-status ok)))
            (should (equal "text/plain; charset=utf-8"
                           (cdr (assoc "Content-Type" (webx-response-headers ok)))))
            (should (equal "nosniff"
                           (cdr (assoc "X-Content-Type-Options" (webx-response-headers ok)))))
            (should (equal path (webx-response-file ok))))
          (should (= 404 (webx-response-status
                          (webx-dispatch
                           (denote-web-routes)
                           (webx-request-create :method 'GET
                                                :path "/src/unknown.org")))))
          (should-not (denote-web-routes--find-by-filename "../etc/passwd"))
          (should-not (denote-web-routes--find-by-filename "a/b.org"))
          (should-not (denote-web-routes--find-by-filename "..")))
      (delete-directory directory t))))

(ert-deftest denote-web-routes-shell-ui-controls-and-cookie ()
  (let ((denote-web-index--ids (make-hash-table :test #'equal))
        (denote-web-display-persistence 'both))
    (let* ((resp (denote-web-routes-shell
                  (webx-request-create :prefix "/denote"
                                       :headers '((:COOKIE . "denote-controls-display=icons")))))
           (html (webx-response-body resp)))
      (should (string-search "data-controls-display=\"icons\"" html))
      (should (string-search "data-show-series=\"when-tree-hidden\"" html))
      (should (string-search "class=\"denote-brand\" href=\"/denote/\"" html))
      (should (string-search ">Tree<" html))
      (should-not (string-search ">Notes<" html))
      (should (string-search "id=\"denote-text-link\"" html))
      (should (string-search "href=\"/denote/browse\"" html))
      (should (string-search ">Filter<" html))
      (should (string-search "id=\"denote-toggle-table\"" html))
      (should (string-search "id=\"denote-controls-icons\"" html))
      (should (string-search "id=\"denote-controls-labels\"" html))
      (should (string-search "id=\"denote-controls-both\"" html))
      (should-not (string-search "Choose a note or use Find a note" html))
      (should-not (string-search "data-webx-tab=\"search\"" html))
      (should-not (string-search "id=\"denote-search\"" html)))))

(provide 'test-denote-web-routes)
;;; test-denote-web-routes.el ends here
