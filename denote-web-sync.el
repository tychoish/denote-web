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

(defun denote-web-sync--silo-root (&optional silo)
  "Return directory root for SILO (ID string, plist, or nil for default)."
  (cond
   ((and (listp silo) (plist-get silo :root))
    (and (plist-get silo :available-p) (plist-get silo :root)))
   (silo
    (when-let* ((entry (denote-web-silo-resolve silo))
                ((plist-get entry :available-p)))
      (plist-get entry :root)))
   (t
    (or (when-let* ((entry (denote-web-silo-resolve nil)))
          (plist-get entry :root))
        (car (denote-directories))))))

(defun denote-web-sync-repository (&optional silo)
  "Find the most specific registered repository containing SILO's notes.
When SILO is nil, inspect the default silo."
  (when-let* (((featurep 'magit-dash))
              (root (denote-web-sync--silo-root silo)))
    (seq-find
     (lambda (repo)
       (file-in-directory-p root (magit-dash-repo-path repo)))
     (seq-sort-by (lambda (repo) (length (magit-dash-repo-path repo)))
                  #'> (copy-sequence magit-dash-repo-list)))))

(defun denote-web-sync--post (repo)
  "Refresh metadata after an operation on any silo matching REPO."
  (when (seq-some (lambda (silo)
                    (and (plist-get silo :available-p)
                         (eq repo (denote-web-sync-repository silo))))
                  (denote-web-silo-list))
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

(defun denote-web-sync--publish (status &optional silo)
  "Record and broadcast sync STATUS for optional SILO to browsers."
  (setq denote-web-sync--last-status status)
  (let ((payload (list :status status
                       :inFlight (if denote-web-sync--in-flight t :false))))
    (when silo
      (setq payload (plist-put payload :silo silo)))
    (webx-apps-broadcast "sync-status" payload)))

(defun denote-web-sync--request-silo (request)
  "Resolve optional `silo' query parameter on REQUEST.
Return a silo plist, or nil when the parameter is invalid/unavailable."
  (let ((param (and request (webx-request-query-param request "silo"))))
    (when-let* ((silo (denote-web-silo-resolve param))
                ((plist-get silo :available-p)))
      silo)))

(defun denote-web-sync-status (request)
  "Return asynchronous git and sync status for REQUEST."
  (let* ((silo (denote-web-sync--request-silo request))
         (silo-id (plist-get silo :id)))
    (cond
     ((null silo)
      (webx-error 404 "Unknown or unavailable silo"))
     ((when-let* ((repo (denote-web-sync-repository silo)))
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
                         (list :available t
                               :silo silo-id
                               :name (magit-dash-repo-name repo)
                               :git (buffer-string)
                               :status denote-web-sync--last-status
                               :inFlight (if denote-web-sync--in-flight t :false))))))
                 (kill-buffer buffer)))))
          :async)))
     (t
      (webx-json (list :available :false
                       :silo silo-id
                       :inFlight :false
                       :status "unavailable"))))))

(defun denote-web-sync-trigger (request)
  "Start explicitly enabled repository sync for REQUEST."
  (cond
   ((not denote-web-allow-repo-sync) (webx-error 403 "Repository sync is disabled"))
   (denote-web-sync--in-flight (webx-error 409 "Repository sync is already running"))
   (t
    (let* ((silo (denote-web-sync--request-silo request))
           (silo-id (plist-get silo :id))
           (repo (and silo (denote-web-sync-repository silo))))
      (cond
       ((null silo) (webx-error 404 "Unknown or unavailable silo"))
       ((null repo) (webx-error 503 "No magit-dash repository"))
       (t
        (setq denote-web-sync--in-flight t)
        (denote-web-sync--publish "running" silo-id)
        (condition-case err
            (let ((default-directory (file-name-as-directory (magit-dash-repo-path repo))))
              (with-temp-buffer
                (setq default-directory (file-name-as-directory (magit-dash-repo-path repo)))
                (magit-dash-save-project-buffers))
              (magit-dash--auto-sync-async
               repo (lambda (status &rest _details)
                      (setq denote-web-sync--in-flight nil)
                      (denote-web-index-build)
                      (denote-web-sync--publish (symbol-name status) silo-id)))
              (webx-json (list :accepted t :silo silo-id) :status 202))
          (error
           (setq denote-web-sync--in-flight nil)
           (denote-web-sync--publish "error" silo-id)
           (webx-error 500 (error-message-string err))))))))))

(provide 'denote-web-sync)
;;; denote-web-sync.el ends here
