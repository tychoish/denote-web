;;; test-denote-web-mutate.el --- Denote mutation tests -*- lexical-binding: t; -*-
;;; Commentary:
;; Mutations run only against temporary note fixtures.
;;; Code:
(require 'ert)
(require 'denote-web)
(ert-deftest denote-web-mutate-disabled ()
  (let ((denote-web-allow-mutations nil))
    (should (= 403 (webx-response-status
                    (denote-web-mutate-note (webx-request-create)))))))

(ert-deftest denote-web-mutate-real-rename-keeps-id ()
  (let* ((directory (make-temp-file "denote-web-mutate-" t))
         (denote-directory directory)
         (denote-web-allow-mutations t)
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-index--paths (make-hash-table :test #'equal))
         (denote-web-index--sequences (make-hash-table :test #'equal))
         (denote-web-after-index-update-functions nil)
         (path (expand-file-name "20261226T090000==7a--old__work.org" directory)))
    (unwind-protect
        (progn
          (write-region "#+title: Old\n" nil path nil 'silent)
          (denote-web-index-build)
          (let ((response (denote-web-mutate-note
                           (webx-request-create
                            :prefix "/denote" :params '(("id" . "20261226T090000"))
                            :body "{\"title\":\"New\",\"tags\":[\"done\"],\"sequence\":\"7b\"}"))))
            (should (= 200 (webx-response-status response)))
            (should (denote-web-index-get "20261226T090000"))
            (should (denote-web-index-by-seq "7b"))
            (should (equal '("done") (plist-get (denote-web-index-get "20261226T090000") :tags)))))
      (seq-do (lambda (buffer)
                (when-let* ((file (buffer-file-name buffer)))
                  (when (file-in-directory-p file directory)
                    (with-current-buffer buffer (set-buffer-modified-p nil))
                    (kill-buffer buffer)))) (buffer-list))
      (delete-directory directory t))))
(provide 'test-denote-web-mutate)
;;; test-denote-web-mutate.el ends here
