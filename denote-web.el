;;; denote-web.el --- Browse Denote notes through webx -*- lexical-binding: t; -*-

;; Author: sam kleinman <sam@tychoish.com>
;; Version: 0.1.0
;; Package-Requires: ((emacs "29.1") (denote "4.1.0") (denote-sequence "0.3.0") (webx "0.1.0") (commonmark-gfm "0.1.0") (logx "0.2.0") (sprite "0.1.0"))
;; Keywords: hypermedia, outlines
;; URL: https://github.com/tychoish/denote-web
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; A mountable Denote browser.  Register explicitly with `denote-web-register'.
;; Loading this library does not start or modify the shared webx server.

;;; Code:

(require 'webx-apps)
(require 'webx-dom)
(require 'denote-web-routes)
(require 'denote-web-cache)

(defconst denote-web--directory
  (file-name-directory (or load-file-name buffer-file-name))
  "Package directory containing browser assets.")

(defgroup denote-web nil
  "Browse Denote notes in a web browser."
  :group 'denote)

(defcustom denote-web-prefix "/denote"
  "Mount prefix for the Denote application."
  :type 'string)

(defcustom denote-web-allow-mutations nil
  "Whether browser requests may change notes."
  :type 'boolean)

(defcustom denote-web-allow-repo-sync nil
  "Whether browser requests may initiate repository synchronization."
  :type 'boolean)

(defcustom denote-web-include-unsequenced t
  "Whether notes without a sequence identifier are included in rendered views."
  :type 'boolean)

;;;###autoload
(defun denote-web-register ()
  "Register Denote routes with the shared webx app registry."
  (webx-apps-register
   'denote :title "Denote" :prefix denote-web-prefix
   :description "Browse and search Denote notes"
   :static-dir (expand-file-name "assets/dist" denote-web--directory)
   :routes (denote-web-routes)))

;;;###autoload
(defun denote-web-start ()
  "Register Denote and start webx unless its shared server is running."
  (interactive)
  (denote-web-cache-load)
  (denote-web-index-build)
  (denote-web-index-install-hooks)
  (when (eq (denote-web-sync-install-hooks) 'unavailable)
    (message "Denote web: magit-dash integration unavailable"))
  (add-hook 'denote-web-after-index-update-functions
            #'denote-web-routes-index-updated)
  (add-hook 'denote-web-after-index-update-functions
            #'denote-web-render-invalidate-cache)
  (denote-web-register)
  (unless webx-apps--server
    (webx-apps-start))
  (denote-web-cache-warmup denote-web-prefix))

;;;###autoload
(defun denote-web-stop ()
  "Unmount Denote from webx."
  (interactive)
  (denote-web-cache-stop-workers)
  (denote-web-cache-save)
  (denote-web-index-remove-hooks)
  (denote-web-sync-install-hooks t)
  (remove-hook 'denote-web-after-index-update-functions
               #'denote-web-routes-index-updated)
  (remove-hook 'denote-web-after-index-update-functions
               #'denote-web-render-invalidate-cache)
  (webx-apps-unregister 'denote))

;;;###autoload
(defun denote-web-open-browser ()
  "Start Denote if necessary and open its browser page."
  (interactive)
  (denote-web-start)
  (webx-apps-open 'denote))

(declare-function webx-build-frontend "webx-build" (&optional directory))
(declare-function webx-check-frontend "webx-build" (&optional directory))
(declare-function webx-test-frontend "webx-build" (&optional directory))

;;;###autoload
(defun denote-web-build-frontend ()
  "Compile and bundle Denote frontend assets using `webx-build'."
  (interactive)
  (require 'webx-build)
  (webx-build-frontend denote-web--directory))

;;;###autoload
(defun denote-web-check-frontend ()
  "Check Denote Eliscript frontend modules using `webx-build'."
  (interactive)
  (require 'webx-build)
  (webx-check-frontend denote-web--directory))

;;;###autoload
(defun denote-web-test-frontend ()
  "Build and test Denote frontend modules using `webx-build'."
  (interactive)
  (require 'webx-build)
  (webx-test-frontend denote-web--directory))

(provide 'denote-web)
;;; denote-web.el ends here
