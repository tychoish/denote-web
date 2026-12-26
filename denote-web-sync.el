;;; denote-web-sync.el --- Optional magit-dash synchronization -*- lexical-binding: t; -*-
;;; Commentary:
;; Only explicit installation changes hooks.  Never loads magit-dash implicitly.
;;; Code:
(require 'denote-web-index)
(require 'webx)
(require 'webx-apps)
(defvar magit-dash-repo-list)
(defvar magit-dash-global-hooks)
(defvar denote-web-allow-repo-sync)
(defvar denote-web-sync--in-flight nil
  "Non-nil while a browser-triggered sync is running.")
(declare-function magit-dash-repo-path "magit-dash" (repo))
(declare-function magit-dash-repo-name "magit-dash" (repo))
(declare-function magit-dash-set-global-hooks "magit-dash" (hooks))
(declare-function magit-dash-save-project-buffers "magit-dash" ())
(declare-function magit-dash--auto-sync-async "magit-dash" (repo on-complete))

(defun denote-web-sync-repository ()
  "Find the most specific registered repository containing Denote notes."
  (when (featurep 'magit-dash)
    (seq-find
     (lambda (repo)
       (file-in-directory-p (car (denote-directories)) (magit-dash-repo-path repo)))
     (seq-sort-by (lambda (repo) (length (magit-dash-repo-path repo)))
                  #'> (copy-sequence magit-dash-repo-list)))))

(defun denote-web-sync--post (repo)
  "Refresh metadata after an operation on the matching REPO."
  (when (eq repo (denote-web-sync-repository))
    (denote-web-index-build)))

(defun denote-web-sync-install-hooks (&optional remove)
  "Install inbound refresh hooks, or REMOVE only this package's hooks.
Return `unavailable' visibly when magit-dash is not loaded."
  (if (not (featurep 'magit-dash))
      'unavailable
    (let ((hooks (copy-tree magit-dash-global-hooks)))
      (seq-do
       (lambda (operation)
         (let* ((slots (plist-get hooks operation))
                (post (remq #'denote-web-sync--post (plist-get slots :post))))
           (unless remove (setq post (append post (list #'denote-web-sync--post))))
           (setq hooks (plist-put hooks operation (plist-put slots :post post)))))
       '(:fetch :pull :commit :sync))
      (magit-dash-set-global-hooks hooks)
      'installed)))

(defvar denote-web-sync--last-status "idle"
  "Last synchronization outcome reported to browsers.")

(defun denote-web-sync--publish (status)
  "Record and broadcast sync STATUS to connected browsers."
  (setq denote-web-sync--last-status status)
  (when webx-apps--server
    (webx-ws-broadcast (webx-server-ws-hub webx-apps--server) "sync-status"
                       (list :status status :inFlight
                             (if denote-web-sync--in-flight t :false)))))

(defun denote-web-sync-status (request)
  "Return asynchronous git and sync status for REQUEST."
  (if-let* ((repo (denote-web-sync-repository)))
      (let ((buffer (generate-new-buffer " *denote-web-git-status*"))
            (default-directory (magit-dash-repo-path repo)))
        (make-process
         :name "denote-web-git-status" :buffer buffer :noquery t
         :command '("git" "status" "--porcelain=v1" "--branch")
         :sentinel
         (lambda (process _event)
           (when (memq (process-status process) '(exit signal))
             (unwind-protect
                 (with-current-buffer buffer
                   (webx-respond
                    request
                    (if (/= 0 (process-exit-status process))
                        (webx-error 500 "Cannot read repository status")
                      (webx-json
                       (list :available t :name (magit-dash-repo-name repo)
                             :git (buffer-string)
                             :status denote-web-sync--last-status
                             :inFlight (if denote-web-sync--in-flight t :false))))))
               (kill-buffer buffer)))))
        :async)
    (webx-json '(:available :false :inFlight :false :status "unavailable"))))

(defun denote-web-sync-trigger (_request)
  "Start explicitly enabled repository sync for REQUEST."
  (cond
   ((not denote-web-allow-repo-sync) (webx-error 403 "Repository sync is disabled"))
   (denote-web-sync--in-flight (webx-error 409 "Repository sync is already running"))
   ((null (denote-web-sync-repository)) (webx-error 503 "No magit-dash repository"))
   (t
    (setq denote-web-sync--in-flight t)
    (denote-web-sync--publish "running")
    (condition-case err
        (let* ((repo (denote-web-sync-repository))
               (default-directory (file-name-as-directory (magit-dash-repo-path repo))))
          (with-temp-buffer
            (setq default-directory (file-name-as-directory (magit-dash-repo-path repo)))
            (magit-dash-save-project-buffers))
          (magit-dash--auto-sync-async
           repo (lambda (status &rest _details)
                  (setq denote-web-sync--in-flight nil)
                  (denote-web-index-build)
                  (denote-web-sync--publish (symbol-name status))))
          (webx-json '(:accepted t) :status 202))
      (error
       (setq denote-web-sync--in-flight nil)
       (denote-web-sync--publish "error")
       (webx-error 500 (error-message-string err)))))))

(provide 'denote-web-sync)
;;; denote-web-sync.el ends here
