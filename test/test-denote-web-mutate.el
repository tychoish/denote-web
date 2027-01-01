;;; test-denote-web-mutate.el --- Denote mutation tests -*- lexical-binding: t; -*-
;;; Commentary:
;; Mutations run only against temporary note fixtures.
;;; Code:
(require 'cl-lib)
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

(ert-deftest denote-web-mutate-creates-note-in-target-silo ()
  (let* ((root (make-temp-file "dw-mut-silo-" t))
         (primary (expand-file-name "main" root))
         (work (expand-file-name "work" root))
         (denote-directory primary)
         (denote-web-allow-mutations t)
         (denote-web-enable-silos t)
         (denote-web-silo-directories (list work))
         (upstream-list (list work))
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-index--paths (make-hash-table :test #'equal))
         (denote-web-index--sequences (make-hash-table :test #'equal))
         (denote-web-index--silo-sequences (make-hash-table :test #'equal))
         (denote-web-after-index-update-functions nil)
         (checked-silo nil))
    (unwind-protect
        (progn
          (make-directory primary t)
          (make-directory work t)
          (cl-progv '(denote-silo-directories) (list upstream-list)
            (cl-letf (((symbol-function 'denote-silo-path-is-silo-p)
                       (lambda (p)
                         (setq checked-silo p)
                         (member p upstream-list))))
              (let ((resp (denote-web-mutate-note
                           (webx-request-create
                            :prefix "/denote"
                            :body "{\"title\":\"Work Note\",\"tags\":[\"task\"],\"silo\":\"work\"}"))))
                (should (= 200 (webx-response-status resp)))
                (should (equal work checked-silo))
                (let* ((payload (json-parse-string (webx-response-body resp)
                                                   :object-type 'plist))
                       (note (denote-web-index-get (plist-get payload :id))))
                  (should (equal "work" (plist-get payload :silo)))
                  (should (equal "work" (plist-get note :silo)))
                  (should (file-in-directory-p (plist-get note :path) work))))
              (should (= 404 (webx-response-status
                              (denote-web-mutate-note
                               (webx-request-create
                                :prefix "/denote"
                                :body "{\"title\":\"Nope\",\"silo\":\"missing\"}"))))))))
      (seq-do (lambda (buffer)
                (when-let* ((file (buffer-file-name buffer)))
                  (when (file-in-directory-p file root)
                    (with-current-buffer buffer (set-buffer-modified-p nil))
                    (kill-buffer buffer)))) (buffer-list))
      (delete-directory root t))))

(ert-deftest denote-web-mutate-journal-gates-and-lifecycle ()
  (let* ((root (make-temp-file "dw-mut-jrn-" t))
         (main (expand-file-name "main" root))
         (jdir (expand-file-name "journal" main))
         (denote-directory main)
         (denote-web-allow-mutations nil)
         (denote-web-enable-journal nil)
         (denote-web-journal-directory jdir)
         (denote-web-journal-keywords '("journal"))
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-index--paths (make-hash-table :test #'equal))
         (denote-web-index--sequences (make-hash-table :test #'equal))
         (denote-web-index--silo-sequences (make-hash-table :test #'equal))
         (denote-web-after-index-update-functions nil))
    (unwind-protect
        (progn
          (make-directory main t)
          ;; Disabled mutations -> 403.
          (should (= 403 (webx-response-status
                          (denote-web-mutate-journal (webx-request-create)))))
          ;; Enabled mutations, disabled journal -> 404.
          (let ((denote-web-allow-mutations t))
            (should (= 404 (webx-response-status
                            (denote-web-mutate-journal (webx-request-create)))))
            ;; Both enabled: create new entry (201), then reuse existing (200).
            (let ((denote-web-enable-journal t))
              (let* ((r1 (denote-web-mutate-journal
                          (webx-request-create
                           :prefix "/denote"
                           :body "{\"date\":\"2026-07-02\"}")))
                     (p1 (json-parse-string (webx-response-body r1)
                                            :object-type 'plist))
                     (r2 (denote-web-mutate-journal
                          (webx-request-create
                           :prefix "/denote"
                           :body "{\"date\":\"2026-07-02\"}")))
                     (p2 (json-parse-string (webx-response-body r2)
                                            :object-type 'plist)))
                (should (= 201 (webx-response-status r1)))
                (should (eq t (plist-get p1 :created)))
                (should (= 200 (webx-response-status r2)))
                (should (eq :false (plist-get p2 :created)))
                (should (equal (plist-get p1 :id) (plist-get p2 :id)))
                ;; Unsaved Emacs buffer rejects mutation with 400.
                (let* ((note (denote-web-index-get (plist-get p1 :id)))
                       (buf (find-file-noselect (plist-get note :path))))
                  (with-current-buffer buf
                    (insert "unsaved")
                    (set-buffer-modified-p t))
                  (should (= 400 (webx-response-status
                                  (denote-web-mutate-journal
                                   (webx-request-create
                                    :prefix "/denote"
                                    :body "{\"date\":\"2026-07-02\"}"))))))))))
      (seq-do (lambda (buffer)
                (when-let* ((file (buffer-file-name buffer)))
                  (when (file-in-directory-p file root)
                    (with-current-buffer buffer (set-buffer-modified-p nil))
                    (kill-buffer buffer)))) (buffer-list))
      (delete-directory root t))))

(provide 'test-denote-web-mutate)
;;; test-denote-web-mutate.el ends here
