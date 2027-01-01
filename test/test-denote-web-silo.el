;;; test-denote-web-silo.el --- Silo discovery tests -*- lexical-binding: t; -*-

;;; Commentary:
;; Tests use isolated temporary directories and never create missing silos.

;;; Code:

(require 'cl-lib)
(require 'ert)
(require 'denote-web-silo)

(ert-deftest denote-web-silo-default-off-returns-only-primary ()
  (let* ((primary (make-temp-file "dw-silo-primary-" t))
         (secondary (make-temp-file "dw-silo-secondary-" t))
         (denote-directory primary)
         (denote-web-enable-silos nil)
         (denote-web-silo-directories (list secondary)))
    (unwind-protect
        (cl-progv '(denote-silo-directories) (list (list secondary))
          (let ((silos (denote-web-silo-list)))
            (should (= 1 (length silos)))
            (should (equal "default" (plist-get (car silos) :id)))
            (should (plist-get (car silos) :default-p))
            (should (plist-get (car silos) :available-p))
            (should (equal (file-name-as-directory primary)
                           (plist-get (car silos) :root)))
            (should-not (denote-web-silo-resolve "dw-silo-secondary"))
            (should (equal "default" (plist-get (denote-web-silo-resolve nil) :id)))))
      (delete-directory primary t)
      (delete-directory secondary t))))

(ert-deftest denote-web-silo-autodiscovery-deduplicates-and-marks-upstream ()
  (let* ((primary (make-temp-file "dw-silo-main-" t))
         (work (make-temp-file "dw-silo-work-" t))
         (denote-directory primary)
         (denote-web-enable-silos t)
         (denote-web-silo-directories nil)
         (upstream-list (list work (directory-file-name work) primary)))
    (unwind-protect
        (cl-progv '(denote-silo-directories) (list upstream-list)
          (cl-letf (((symbol-function 'denote-silo-path-is-silo-p)
                     (lambda (p) (and (member p upstream-list) t))))
            (let ((silos (denote-web-silo-list)))
              (should (= 2 (length silos)))
              (should (plist-get (car silos) :silo-p))
              (should (plist-get (cadr silos) :silo-p))
              (should (plist-get (cadr silos) :available-p))
              (should (equal work (directory-file-name
                                   (plist-get (cadr silos) :root))))
              (should (equal work (denote-web-silo-upstream-path (cadr silos))))
              (should (equal (plist-get (cadr silos) :id)
                             (plist-get (denote-web-silo-for-path
                                         (expand-file-name "note.org" work))
                                        :id))))))
      (delete-directory primary t)
      (delete-directory work t))))

(ert-deftest denote-web-silo-explicit-override-beats-upstream ()
  (let* ((primary (make-temp-file "dw-silo-p-" t))
         (override (make-temp-file "dw-silo-override-" t))
         (ignored (make-temp-file "dw-silo-ignored-" t))
         (denote-directory primary)
         (denote-web-enable-silos t)
         (denote-web-silo-directories (list override)))
    (unwind-protect
        (cl-progv '(denote-silo-directories) (list (list ignored))
          (let ((silos (denote-web-silo-list)))
            (should (= 2 (length silos)))
            (should (equal (file-name-as-directory override)
                           (plist-get (cadr silos) :root)))))
      (delete-directory primary t)
      (delete-directory override t)
      (delete-directory ignored t))))

(ert-deftest denote-web-silo-slug-collisions-use-deterministic-hash ()
  (let* ((root (make-temp-file "dw-silo-collide-" t))
         (primary (expand-file-name "garen/denote/" root))
         (alpha (expand-file-name "alpha/denote/" root))
         (beta (expand-file-name "beta/denote/" root))
         (denote-directory primary)
         (denote-web-enable-silos t)
         (denote-web-silo-directories (list alpha beta)))
    (unwind-protect
        (progn
          (make-directory primary t)
          (make-directory alpha t)
          (make-directory beta t)
          (let* ((silos (denote-web-silo-list))
                 (ids (mapcar (lambda (s) (plist-get s :id)) silos))
                 (alpha-silo (nth 1 silos))
                 (beta-silo (nth 2 silos)))
            (should (= 3 (length (delete-dups (copy-sequence ids)))))
            (should (equal "default" (car ids)))
            (should (string-match-p "\\`denote-[0-9a-f]\\{6\\}\\'"
                                    (plist-get alpha-silo :id)))
            (should (string-match-p "\\`denote-[0-9a-f]\\{6\\}\\'"
                                    (plist-get beta-silo :id)))
            (should (string-match-p "alpha/denote\\'" (plist-get alpha-silo :label)))
            (should (string-match-p "beta/denote\\'" (plist-get beta-silo :label)))
            ;; Deterministic regardless of list order.
            (let ((denote-web-silo-directories (list beta alpha)))
              (should (equal (plist-get alpha-silo :id)
                             (plist-get (nth 2 (denote-web-silo-list)) :id))))))
      (delete-directory root t))))

(ert-deftest denote-web-silo-missing-dir-not-created ()
  (let* ((primary (make-temp-file "dw-silo-avail-" t))
         (missing (expand-file-name "unmounted/denote/" primary))
         (denote-directory primary)
         (denote-web-enable-silos t)
         (denote-web-silo-directories (list missing)))
    (unwind-protect
        (let* ((silos (denote-web-silo-list))
               (second (cadr silos)))
          (should (= 2 (length silos)))
          (should-not (plist-get second :available-p))
          (should-not (file-exists-p missing))
          (should (equal missing (plist-get (denote-web-silo-resolve
                                             (plist-get second :id))
                                            :root))))
      (delete-directory primary t))))

(ert-deftest denote-web-silo-unknown-id-and-base-path ()
  (let* ((primary (make-temp-file "dw-silo-res-" t))
         (denote-directory primary)
         (denote-web-enable-silos t)
         (denote-web-silo-directories nil))
    (unwind-protect
        (progn
          (should-not (denote-web-silo-resolve "nonexistent"))
          (should-not (denote-web-silo-resolve "../escape"))
          (should (equal "/denote" (denote-web-silo-base-path "default" "/denote")))
          (should (equal "" (denote-web-silo-base-path nil "")))
          (should (equal "/denote/s/work"
                         (denote-web-silo-base-path "work" "/denote")))
          (should (equal "/s/work" (denote-web-silo-base-path "work" ""))))
      (delete-directory primary t))))

(provide 'test-denote-web-silo)
;;; test-denote-web-silo.el ends here
