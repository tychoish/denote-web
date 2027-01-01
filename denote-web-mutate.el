;;; denote-web-mutate.el --- Opt-in mutations through Denote APIs -*- lexical-binding: t; -*-
;;; Commentary:
;; Transport CSRF/origin checks are supplied by webx-tailnet middleware.
;; Optional `denote-silo' and `denote-journal' helpers are delegated to
;; via `fboundp' guards without hard or optional `require' calls.
;;; Code:
(require 'denote-web-index)
(require 'webx)
(defvar denote-web-allow-mutations)
(defvar denote-silo-directories)
(defvar denote-journal-directory)
(declare-function denote-silo-path-is-silo-p "denote-silo" (path))
(declare-function denote-silo-with-silo "denote-silo" (silo &rest body))
(declare-function denote-journal-path-to-new-or-existing-entry
                  "denote-journal" (&optional date interval))
(declare-function denote-journal-new-entry "denote-journal" (&optional date))

(defun denote-web-mutate--validate (data)
  "Validate supported title, tags, sequence, and silo values in DATA."
  (unless (and (proper-list-p data) (zerop (% (length data) 2))
               (seq-every-p (lambda (pair) (keywordp (car pair))) (seq-partition data 2)))
    (user-error "Expected a JSON object"))
  (seq-do
   (lambda (key)
     (when (and (plist-member data key) (not (stringp (plist-get data key))))
       (user-error "%s must be a string" key))) '(:title :sequence :silo))
  (when (and (plist-member data :tags)
             (not (and (listp (plist-get data :tags))
                       (seq-every-p #'stringp (plist-get data :tags)))))
    (user-error "tags must be an array of strings")))

(defun denote-web-mutate--validate-journal (data)
  "Validate optional date, interval, silo, title, and new fields in DATA."
  (unless (and (proper-list-p data) (zerop (% (length data) 2))
               (seq-every-p (lambda (pair) (keywordp (car pair))) (seq-partition data 2)))
    (user-error "Expected a JSON object"))
  (seq-do
   (lambda (key)
     (when (and (plist-member data key)
                (plist-get data key)
                (not (stringp (plist-get data key))))
       (user-error "%s must be a string" key))) '(:date :interval :silo :title))
  (when-let* ((interval (plist-get data :interval)))
    (unless (member interval '("daily" "weekly" "monthly" "yearly"))
      (user-error "interval must be daily, weekly, monthly, or yearly"))))

(defun denote-web-mutate--resolve-silo (request &optional data)
  "Resolve active silo from REQUEST query or JSON DATA.
Return a silo plist when valid and available, or nil otherwise."
  (let* ((param (or (and request (webx-request-query-param request "silo"))
                    (plist-get data :silo)))
         (silo (denote-web-silo-resolve param)))
    (when (and silo (plist-get silo :available-p))
      silo)))

(defun denote-web-mutate--in-silo (silo thunk)
  "Call THUNK with `denote-directory' bound to SILO's root directory.
Uses `denote-silo-path-is-silo-p' when loaded; avoids calling the
`denote-silo-with-silo' macro directly when compiled without it."
  (let ((root (plist-get silo :root))
        (upstream (denote-web-silo-upstream-path silo)))
    (if (and upstream
             (fboundp 'denote-silo-path-is-silo-p)
             (denote-silo-path-is-silo-p upstream))
        (let ((denote-directory upstream))
          (funcall thunk))
      (let ((denote-directory root))
        (funcall thunk)))))

(defun denote-web-mutate--parse-optional-json (request)
  "Parse JSON body from REQUEST, returning nil for empty bodies."
  (let ((body (and request (webx-request-body request))))
    (if (or (null body) (string-empty-p (string-trim body)))
        nil
      (webx-request-json request))))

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
               (silo-id nil)
               (path nil))
          (denote-web-mutate--validate data)
          (when (and id (null note)) (user-error "Unknown note"))
          (when-let* ((buffer (and note (get-file-buffer (plist-get note :path)))))
            (when (buffer-modified-p buffer)
              (user-error "Note has unsaved changes in Emacs")))
          (cond
           (id
            (setq silo-id (or (plist-get note :silo) denote-web-silo-default-id))
            (denote-rename-file
             (plist-get note :path)
             (if (plist-member data :title) (plist-get data :title) 'keep-current)
             (if (plist-member data :tags) (plist-get data :tags) 'keep-current)
             (if (plist-member data :sequence) (plist-get data :sequence) 'keep-current)
             'keep-current 'keep-current)
            (denote-web-index-build)
            (webx-json (list :id id
                             :silo silo-id
                             :url (concat (webx-request-prefix request) "/n/" id))))
           (t
            (let ((silo (denote-web-mutate--resolve-silo request data)))
              (if (null silo)
                  (webx-error 404 "Unknown or unavailable silo")
                (unless (and (plist-get data :title)
                             (not (string-empty-p (plist-get data :title))))
                  (user-error "A title is required"))
                (setq silo-id (plist-get silo :id))
                (setq path (denote-web-mutate--in-silo
                            silo
                            (lambda ()
                              (denote (plist-get data :title)
                                      (plist-get data :tags)
                                      'org
                                      denote-directory
                                      nil nil
                                      (or (plist-get data :sequence) "")))))
                (setq id (denote-retrieve-filename-identifier path))
                (denote-web-index-build)
                (webx-json (list :id id
                                 :silo silo-id
                                 :url (concat (webx-request-prefix request) "/n/" id))))))))
      (user-error (webx-error 400 (error-message-string err)))
      (json-parse-error (webx-error 400 "Invalid JSON")))))

(defun denote-web-mutate--journal-match-p (entry target-time interval)
  "Return non-nil when journal ENTRY matches TARGET-TIME under INTERVAL."
  (when-let* ((date (plist-get entry :journal-date))
              ((plist-get entry :is-journal)))
    (pcase interval
      ('daily (equal date (format-time-string "%F" target-time)))
      ('weekly (equal (format-time-string "%Y-%V" (date-to-time (concat date " 12:00:00")))
                      (format-time-string "%Y-%V" target-time)))
      ('monthly (string-prefix-p (format-time-string "%Y-%m" target-time) date))
      ('yearly (string-prefix-p (format-time-string "%Y-" target-time) date))
      (_ (equal date (format-time-string "%F" target-time))))))

(defun denote-web-mutate--create-journal-entry (silo jcfg target-time date-arg
                                                     interval title force-new)
  "Create a journal entry in SILO under JCFG for TARGET-TIME.
Delegates to `denote-journal' entry helpers when loaded and safe."
  (let* ((jdir (plist-get jcfg :directory))
         (date-str (or date-arg (format-time-string "%F" target-time)))
         (can-upstream (and (plist-get silo :default-p)
                            (not (plist-get jcfg :keyword-function-p))
                            (null denote-web-journal-directory)
                            (null denote-web-journal-keywords)))
         (denote-save-buffers t))
    (cond
     ((and can-upstream
           (not force-new)
           (fboundp 'denote-journal-path-to-new-or-existing-entry))
      (denote-web-mutate--in-silo
       silo
       (lambda ()
         (denote-journal-path-to-new-or-existing-entry date-str interval))))
     ((and can-upstream (fboundp 'denote-journal-new-entry))
      (denote-web-mutate--in-silo
       silo
       (lambda ()
         (save-window-excursion
           (denote-journal-new-entry date-str)
           (save-buffer)
           (buffer-file-name)))))
     (t
      (unless (file-directory-p jdir)
        (make-directory jdir t))
      (let* ((keywords (plist-get jcfg :keywords))
             (entry-title (or (and title (not (string-empty-p title)) title)
                              (format-time-string "%A %-e %B %Y" target-time))))
        (denote entry-title keywords 'org jdir date-str nil nil))))))

(defun denote-web-mutate-journal (request)
  "Open or create an opt-in journal entry described by REQUEST."
  (cond
   ((not denote-web-allow-mutations)
    (webx-error 403 "Note mutations are disabled"))
   ((not denote-web-enable-journal)
    (webx-error 404 "Journal is disabled"))
   (t
    (condition-case err
        (let* ((data (denote-web-mutate--parse-optional-json request))
               (_ (denote-web-mutate--validate-journal data))
               (silo (denote-web-mutate--resolve-silo request data)))
          (if (null silo)
              (webx-error 404 "Unknown or unavailable silo")
            (let* ((silo-id (plist-get silo :id))
                   (date-arg (plist-get data :date))
                   (target-time (if date-arg
                                    (or (denote-valid-date-p date-arg)
                                        (user-error "Invalid date: %s" date-arg))
                                  (current-time)))
                   (iso-date (format-time-string "%F" target-time))
                   (interval (intern (or (plist-get data :interval) "daily")))
                   (force-new (and (plist-get data :new)
                                   (not (eq (plist-get data :new) :false))))
                   (jcfg (denote-web-journal-config (plist-get silo :root)))
                   (matches (seq-filter
                             (lambda (entry)
                               (denote-web-mutate--journal-match-p
                                entry target-time interval))
                             (denote-web-index-notes silo-id t)))
                   (existing (car (sort matches
                                        (lambda (a b)
                                          (string-greaterp (plist-get a :id)
                                                           (plist-get b :id)))))))
              (dolist (entry matches)
                (when-let* ((buf (get-file-buffer (plist-get entry :path))))
                  (when (buffer-modified-p buf)
                    (user-error "Journal entry has unsaved changes in Emacs"))))
              (if (and existing (not force-new))
                  (let ((id (plist-get existing :id)))
                    (webx-json
                     (list :id id
                           :silo silo-id
                           :date (plist-get existing :journal-date)
                           :created :false
                           :url (concat (webx-request-prefix request) "/n/" id))
                     :status 200))
                (let* ((path (denote-web-mutate--create-journal-entry
                              silo jcfg target-time date-arg interval
                              (plist-get data :title) force-new))
                       (id (denote-retrieve-filename-identifier path)))
                  (denote-web-index-build)
                  (webx-json
                   (list :id id
                         :silo silo-id
                         :date iso-date
                         :created t
                         :url (concat (webx-request-prefix request) "/n/" id))
                   :status 201))))))
      (user-error (webx-error 400 (error-message-string err)))
      (json-parse-error (webx-error 400 "Invalid JSON"))))))

(provide 'denote-web-mutate)
;;; denote-web-mutate.el ends here
