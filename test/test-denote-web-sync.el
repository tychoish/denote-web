;;; test-denote-web-sync.el --- Optional sync tests -*- lexical-binding: t; -*-
;;; Commentary:
;; No git operations run in these tests.
;;; Code:
(require 'cl-lib)
(require 'ert)
(require 'denote-web)
(require 'magit-dash)

(ert-deftest denote-web-sync-gates-and-lock ()
  (let ((denote-web-allow-repo-sync nil)
        (denote-web-sync--in-flight nil))
    (should (= 403 (webx-response-status (denote-web-sync-trigger nil))))
    (setq denote-web-allow-repo-sync t)
    (setq denote-web-sync--in-flight t)
    (should (= 409 (webx-response-status (denote-web-sync-trigger nil))))))

(ert-deftest denote-web-sync-discovery-and-hook-preservation ()
  (let* ((directory (make-temp-file "denote-web-repo-" t))
         (denote-directory (expand-file-name "denote" directory))
         (repo (magit-dash-repo--make :name "fixture" :path directory))
         (magit-dash-repo-list (list repo))
         (magit-dash-global-hooks '(:pull (:post (ignore)))))
    (unwind-protect
        (progn
          (make-directory denote-directory)
          (should (eq repo (denote-web-sync-repository)))
          (denote-web-sync-install-hooks)
          (denote-web-sync-install-hooks)
          (should (equal '(ignore denote-web-sync--post)
                         (plist-get (plist-get magit-dash-global-hooks :pull) :post)))
          (denote-web-sync-install-hooks t)
          (should (equal '(ignore)
                         (plist-get (plist-get magit-dash-global-hooks :pull) :post))))
      (delete-directory directory t))))

(ert-deftest denote-web-sync-silo-scoped-discovery-and-post ()
  (let* ((root (make-temp-file "dw-sync-silos-" t))
         (primary (expand-file-name "main" root))
         (secondary (expand-file-name "work" root))
         (repo-main (magit-dash-repo--make :name "main-repo" :path primary))
         (repo-work (magit-dash-repo--make :name "work-repo" :path secondary))
         (denote-directory primary)
         (denote-web-enable-silos t)
         (denote-web-silo-directories (list secondary))
         (magit-dash-repo-list (list repo-main repo-work))
         (rebuilt 0))
    (unwind-protect
        (progn
          (make-directory primary t)
          (make-directory secondary t)
          (should (eq repo-main (denote-web-sync-repository)))
          (should (eq repo-main (denote-web-sync-repository "default")))
          (should (eq repo-work (denote-web-sync-repository "work")))
          (should-not (denote-web-sync-repository "unknown"))
          (cl-letf (((symbol-function 'denote-web-index-build)
                     (lambda (&rest _) (setq rebuilt (1+ rebuilt)))))
            (denote-web-sync--post repo-work)
            (should (= 1 rebuilt))
            (denote-web-sync--post (magit-dash-repo--make :name "other" :path "/tmp"))
            (should (= 1 rebuilt)))
          (should (= 404 (webx-response-status
                          (denote-web-sync-status
                           (webx-request-create :query '(("silo" . "unknown"))))))))
      (delete-directory root t))))

(provide 'test-denote-web-sync)
;;; test-denote-web-sync.el ends here
