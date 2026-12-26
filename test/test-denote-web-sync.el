;;; test-denote-web-sync.el --- Optional sync tests -*- lexical-binding: t; -*-
;;; Commentary:
;; No git operations run in these tests.
;;; Code:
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

(provide 'test-denote-web-sync)
;;; test-denote-web-sync.el ends here
