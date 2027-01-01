;;; denote-web-journal.el --- Opt-in Denote journal helpers -*- lexical-binding: t; -*-

;;; Commentary:
;; Read-only journal classification, date decoding, grouping, month
;; calendar construction, and neighbor lookup.  Never requires
;; `denote-journal' and never creates directories during scans.

;;; Code:

(require 'calendar)
(require 'cl-lib)
(require 'denote)
(require 'map)
(require 'seq)
(require 'subr-x)

(defvar denote-journal-directory)
(defvar denote-journal-keyword)
(declare-function denote-journal-file-is-journal-p "denote-journal" (file))
(declare-function denote-journal-filename-is-journal-p "denote-journal" (filename))
(declare-function denote-journal-new-entry "denote-journal" (&optional date))
(declare-function denote-journal-path-to-new-or-existing-entry
                  "denote-journal" (&optional date interval))

(defcustom denote-web-enable-journal nil
  "Whether journal classification, routes, and UI are enabled."
  :type 'boolean
  :group 'denote-web)

(defcustom denote-web-include-journal nil
  "Whether unsequenced journal notes appear in Tree and Table views.
Only applies when `denote-web-enable-journal' is non-nil."
  :type 'boolean
  :group 'denote-web)

(defcustom denote-web-journal-directory nil
  "Override directory for journal entries, or nil to auto-detect."
  :type '(choice (const :tag "Auto-detect" nil) directory)
  :group 'denote-web)

(defcustom denote-web-journal-keywords nil
  "Override keyword list identifying journal entries, or nil to auto-detect."
  :type '(choice (const :tag "Auto-detect" nil) (repeat string))
  :group 'denote-web)

(defcustom denote-web-journal-fallback-keywords '("journal")
  "Keywords used when `denote-journal-keyword' is unavailable or a function."
  :type '(repeat string)
  :group 'denote-web)

(defcustom denote-web-journal-include-root-matches nil
  "Whether keyword-matching notes outside the journal directory are journals."
  :type 'boolean
  :group 'denote-web)

(defvar denote-web-journal--warned-unloaded nil
  "Non-nil once a message about unloaded `denote-journal' has been logged.")

(defvar denote-web-journal--warned-fn-keyword nil
  "Non-nil once a message about function-valued keyword has been logged.")

(defun denote-web-journal--primary-root ()
  "Return the primary Denote directory without creating it, or nil."
  (cond
   ((stringp denote-directory)
    (file-name-as-directory (expand-file-name denote-directory)))
   ((and (listp denote-directory) (stringp (car denote-directory)))
    (file-name-as-directory (expand-file-name (car denote-directory))))
   (t nil)))

(defun denote-web-journal--resolve-directory (root)
  "Resolve journal directory for silo ROOT without creating it.
Return a cons cell (DIR . FLAT-P)."
  (cond
   ((stringp denote-web-journal-directory)
    (let ((dir (file-name-as-directory
                (if (file-name-absolute-p denote-web-journal-directory)
                    (expand-file-name denote-web-journal-directory)
                  (expand-file-name denote-web-journal-directory root)))))
      (cons dir (and root (equal dir root) t))))
   ((boundp 'denote-journal-directory)
    (cond
     ((stringp denote-journal-directory)
      (let* ((primary (denote-web-journal--primary-root))
             (upstream-dir (file-name-as-directory
                            (expand-file-name denote-journal-directory))))
        (if (and root primary (not (equal root primary)))
            (cons (file-name-as-directory (expand-file-name "journal" root)) nil)
          (cons upstream-dir (and root (equal upstream-dir root) t)))))
     ((null denote-journal-directory)
      (cons root t))
     (t (cons (and root (file-name-as-directory (expand-file-name "journal" root)))
              nil))))
   (root
    (cons (file-name-as-directory (expand-file-name "journal" root)) nil))
   (t (cons nil nil))))

(defun denote-web-journal--resolve-keywords ()
  "Resolve journal keywords without invoking function-valued variables.
Return a cons cell (KEYWORDS . FUNCTION-P)."
  (cond
   (denote-web-journal-keywords
    (cons (if (stringp denote-web-journal-keywords)
              (list denote-web-journal-keywords)
            (copy-sequence denote-web-journal-keywords))
          nil))
   ((boundp 'denote-journal-keyword)
    (cond
     ((stringp denote-journal-keyword)
      (cons (list denote-journal-keyword) nil))
     ((null denote-journal-keyword)
      (cons nil nil))
     ((proper-list-p denote-journal-keyword)
      (cons (copy-sequence denote-journal-keyword) nil))
     ((functionp denote-journal-keyword)
      (when (and denote-web-enable-journal
                 (not denote-web-journal--warned-fn-keyword))
        (setq denote-web-journal--warned-fn-keyword t)
        (message
         "Denote web: skipping function-valued denote-journal-keyword; using fallback %S"
         denote-web-journal-fallback-keywords))
      (cons (copy-sequence denote-web-journal-fallback-keywords) t))
     (t (cons (copy-sequence denote-web-journal-fallback-keywords) nil))))
   (t (cons (copy-sequence denote-web-journal-fallback-keywords) nil))))

(defun denote-web-journal--upstream-dir-ready-p ()
  "Return non-nil when calling `(denote-journal-directory)' will not mkdir."
  (and (boundp 'denote-journal-directory)
       (cond
        ((stringp denote-journal-directory)
         (file-directory-p denote-journal-directory))
        ((null denote-journal-directory)
         (when-let* ((primary (denote-web-journal--primary-root)))
           (file-directory-p primary)))
        (t nil))))

(defun denote-web-journal-config (&optional silo-root)
  "Return resolved read-only journal configuration plist for SILO-ROOT.
Never invokes `denote-journal-directory' when the directory is missing
and never invokes function-valued `denote-journal-keyword'."
  (when (and denote-web-enable-journal
             (not (featurep 'denote-journal))
             (not denote-web-journal--warned-unloaded))
    (setq denote-web-journal--warned-unloaded t)
    (message
     "Denote web: denote-web-enable-journal is set, but denote-journal is not loaded"))
  (let* ((primary (denote-web-journal--primary-root))
         (root (if (stringp silo-root)
                   (file-name-as-directory (expand-file-name silo-root))
                 primary))
         (dir-info (denote-web-journal--resolve-directory root))
         (dir (car dir-info))
         (flat-p (cdr dir-info))
         (kw-info (denote-web-journal--resolve-keywords))
         (keywords (car kw-info))
         (fn-kw-p (cdr kw-info))
         (same-silo-p (or (null root) (null primary) (equal root primary)))
         (can-delegate-p
          (and (fboundp 'denote-journal-file-is-journal-p)
               (null denote-web-journal-directory)
               (null denote-web-journal-keywords)
               (not fn-kw-p)
               same-silo-p
               (denote-web-journal--upstream-dir-ready-p)
               t))
         (external-p
          (and dir root (not flat-p)
               (not (file-in-directory-p dir root))
               t)))
    (list :enabled-p (and denote-web-enable-journal t)
          :upstream-loaded-p (and (featurep 'denote-journal) t)
          :directory dir
          :flat-p (and flat-p t)
          :external-p external-p
          :available-p (and dir (file-directory-p dir) (file-readable-p dir) t)
          :keywords keywords
          :keyword-function-p (and fn-kw-p t)
          :include-root-matches-p (and denote-web-journal-include-root-matches t)
          :can-delegate-p can-delegate-p)))

(defun denote-web-journal--keywords-match-p (path tags keywords)
  "Return non-nil when PATH or TAGS contain every keyword in KEYWORDS."
  (if (null keywords)
      t
    (let ((note-tags (or tags (denote-retrieve-filename-keywords-as-list path))))
      (seq-every-p (lambda (kw) (member kw note-tags)) keywords))))

(defun denote-web-journal-note-p (path &optional tags config)
  "Return non-nil when PATH is a journal entry under journal CONFIG.
Returns nil when `denote-web-enable-journal' is nil.  Optional TAGS
avoids re-parsing filename keywords."
  (when (and denote-web-enable-journal
             (stringp path)
             (denote-file-has-denoted-filename-p path))
    (let* ((cfg (or config (denote-web-journal-config)))
           (dir (plist-get cfg :directory))
           (include-root (plist-get cfg :include-root-matches-p))
           (keywords (plist-get cfg :keywords)))
      (cond
       ((plist-get cfg :can-delegate-p)
        (or (and (denote-journal-file-is-journal-p path) t)
            (and include-root
                 (if (fboundp 'denote-journal-filename-is-journal-p)
                     (and (denote-journal-filename-is-journal-p path) t)
                   (denote-web-journal--keywords-match-p path tags keywords)))))
       (t
        (let ((dir-match (or include-root
                             (and dir (file-in-directory-p path dir)))))
          (and dir-match
               (denote-web-journal--keywords-match-p path tags keywords)
               t)))))))

(defun denote-web-journal-entry-date (id-or-note)
  "Return ISO date string YYYY-MM-DD for ID-OR-NOTE via `denote-id-to-date'."
  (let ((id (if (stringp id-or-note) id-or-note (plist-get id-or-note :id))))
    (when (and (stringp id) (denote-date-identifier-p id))
      (denote-id-to-date id))))

(defun denote-web-journal--entry-date-key (entry)
  "Return ISO date string for journal ENTRY plist."
  (or (plist-get entry :journal-date)
      (denote-web-journal-entry-date entry)))

(defun denote-web-journal--sort-desc (entries)
  "Return ENTRIES sorted newest-first by journal date, then ID descending."
  (sort
   (seq-filter #'denote-web-journal--entry-date-key entries)
   (lambda (a b)
     (let ((da (denote-web-journal--entry-date-key a))
           (db (denote-web-journal--entry-date-key b)))
       (if (equal da db)
           (string-greaterp (or (plist-get a :id) "")
                            (or (plist-get b :id) ""))
         (string-greaterp da db))))))

(defun denote-web-journal--sort-asc (entries)
  "Return ENTRIES sorted oldest-first by journal date, then ID ascending."
  (nreverse (denote-web-journal--sort-desc entries)))

(defun denote-web-journal-months (entries)
  "Return month summary plists for ENTRIES, sorted newest-first."
  (let ((counts (make-hash-table :test #'equal)))
    (dolist (entry entries)
      (when-let* ((date (denote-web-journal--entry-date-key entry)))
        (let ((key (substring date 0 7)))
          (setf (map-elt counts key) (1+ (map-elt counts key 0))))))
    (let ((keys (sort (map-keys counts) #'string-greaterp)))
      (seq-map
       (lambda (key)
         (list :key key
               :year (string-to-number (substring key 0 4))
               :month (string-to-number (substring key 5 7))
               :count (map-elt counts key)))
       keys))))

(defun denote-web-journal-group (entries)
  "Group journal ENTRIES into reverse-chronological year and month plists."
  (let ((sorted (denote-web-journal--sort-desc entries))
        (years nil)
        (cur-year nil)
        (cur-months nil)
        (cur-month nil)
        (cur-items nil))
    (cl-flet ((flush-month ()
                (when cur-month
                  (push (list :month cur-month
                              :key (format "%04d-%02d" cur-year cur-month)
                              :entries (nreverse cur-items))
                        cur-months)
                  (setq cur-month nil cur-items nil)))
              (flush-year ()
                (when cur-year
                  (push (list :year cur-year
                              :months (nreverse cur-months))
                        years)
                  (setq cur-year nil cur-months nil))))
      (dolist (entry sorted)
        (let* ((date (denote-web-journal--entry-date-key entry))
               (year (string-to-number (substring date 0 4)))
               (month (string-to-number (substring date 5 7))))
          (when (not (eql year cur-year))
            (flush-month)
            (flush-year)
            (setq cur-year year))
          (when (not (eql month cur-month))
            (flush-month)
            (setq cur-month month))
          (push entry cur-items)))
      (flush-month)
      (flush-year))
    (nreverse years)))

(defun denote-web-journal-month-calendar (entries year month)
  "Build calendar grid metadata for ENTRIES in integer YEAR and MONTH."
  (let ((prefix (format "%04d-%02d-" year month))
        (counts (make-hash-table :test #'eql)))
    (dolist (entry entries)
      (when-let* ((date (denote-web-journal--entry-date-key entry))
                  ((string-prefix-p prefix date)))
        (let ((day (string-to-number (substring date 8 10))))
          (setf (map-elt counts day) (1+ (map-elt counts day 0))))))
    (let ((days-alist (sort (map-pairs counts) (lambda (a b) (< (car a) (car b))))))
      (list :year year
            :month month
            :days-in-month (calendar-last-day-of-month month year)
            :first-weekday (calendar-day-of-week (list month 1 year))
            :days days-alist))))

(defun denote-web-journal-neighbors (entries id)
  "Return plist `(:prev ENTRY :next ENTRY)' for ID within ENTRIES.
Prev is the older entry and next is the newer entry.  Return nil when
ID is absent from ENTRIES."
  (let* ((ordered (denote-web-journal--sort-asc entries))
         (idx (seq-position ordered id (lambda (entry target)
                                         (equal (plist-get entry :id) target)))))
    (when idx
      (list :prev (when (> idx 0) (nth (1- idx) ordered))
            :next (nth (1+ idx) ordered)))))

(provide 'denote-web-journal)
;;; denote-web-journal.el ends here
