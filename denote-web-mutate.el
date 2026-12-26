;;; denote-web-mutate.el --- Opt-in mutations through Denote APIs -*- lexical-binding: t; -*-
;;; Commentary:
;; Transport CSRF/origin checks are supplied by webx-tailnet middleware.
;;; Code:
(require 'denote-web-index)
(require 'webx)
(defvar denote-web-allow-mutations)

(defun denote-web-mutate--validate (data)
  "Validate supported title, tags and sequence values in DATA."
  (unless (and (proper-list-p data) (zerop (% (length data) 2))
               (seq-every-p (lambda (pair) (keywordp (car pair))) (seq-partition data 2)))
    (user-error "Expected a JSON object"))
  (seq-do
   (lambda (key)
     (when (and (plist-member data key) (not (stringp (plist-get data key))))
       (user-error "%s must be a string" key))) '(:title :sequence))
  (when (and (plist-member data :tags)
             (not (and (listp (plist-get data :tags))
                       (seq-every-p #'stringp (plist-get data :tags)))))
    (user-error "tags must be an array of strings")))

(defun denote-web-mutate-note (request)
  "Apply an explicitly enabled note mutation described by REQUEST."
  (if (not denote-web-allow-mutations)
      (webx-error 403 "Note mutations are disabled")
    (condition-case err
        (let* ((data (webx-request-json request))
               (id (webx-request-param request "id"))
               (note (when id (denote-web-index-get id)))
               (denote-rename-confirmations nil)
               (denote-save-buffers t)
               (path nil))
          (denote-web-mutate--validate data)
          (when (and id (null note)) (user-error "Unknown note"))
          (when-let* ((buffer (and note (get-file-buffer (plist-get note :path)))))
            (when (buffer-modified-p buffer)
              (user-error "Note has unsaved changes in Emacs")))
          (cond
           (id
            (denote-rename-file
             (plist-get note :path)
             (if (plist-member data :title) (plist-get data :title) 'keep-current)
             (if (plist-member data :tags) (plist-get data :tags) 'keep-current)
             (if (plist-member data :sequence) (plist-get data :sequence) 'keep-current)
             'keep-current 'keep-current))
           (t
            (unless (and (plist-get data :title)
                         (not (string-empty-p (plist-get data :title))))
              (user-error "A title is required"))
            (setq path (denote (plist-get data :title) (plist-get data :tags) 'org
                               (car (denote-directories)) nil nil
                               (or (plist-get data :sequence) "")))
            (setq id (denote-retrieve-filename-identifier path))))
          (denote-web-index-build)
          (webx-json (list :id id :url (concat (webx-request-prefix request) "/n/" id))))
      (user-error (webx-error 400 (error-message-string err)))
      (json-parse-error (webx-error 400 "Invalid JSON")))))

(provide 'denote-web-mutate)
;;; denote-web-mutate.el ends here
