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

(provide 'test-denote-web-routes)
;;; test-denote-web-routes.el ends here
