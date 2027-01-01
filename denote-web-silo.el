;;; denote-web-silo.el --- Opt-in Denote silo discovery -*- lexical-binding: t; -*-

;;; Commentary:
;; Read-only discovery, slug generation, and resolution for Denote silos.
;; Secondary silos are disabled by default and never loaded via `require'.
;; When `denote-silo' is already loaded, upstream membership is delegated
;; to `denote-silo-path-is-silo-p'.

;;; Code:

(require 'denote)
(require 'map)
(require 'seq)
(require 'subr-x)

(defvar denote-silo-directories)
(declare-function denote-silo-path-is-silo-p "denote-silo" (path))

(defconst denote-web-silo-default-id "default"
  "Stable silo identifier for the primary Denote directory.")

(defcustom denote-web-enable-silos nil
  "Whether secondary Denote silos are discovered and indexed.
When nil, only the primary Denote directory is exposed as the
default silo."
  :type 'boolean
  :group 'denote-web)

(defcustom denote-web-silo-directories nil
  "Explicit list of secondary Denote silo directories.
When nil and `denote-web-enable-silos' is non-nil, secondary silos
are discovered from `denote-directory' and `denote-silo-directories'."
  :type '(repeat directory)
  :group 'denote-web)

(defcustom denote-web-silo-include-missing nil
  "Whether missing or unreadable silos appear in switcher UIs.
Missing silos are still reported with `:available-p' nil by
`denote-web-silo-list' and never trigger directory creation."
  :type 'boolean
  :group 'denote-web)

(defun denote-web-silo--normalize-dir (path)
  "Return expanded PATH with a trailing slash, without creating it."
  (file-name-as-directory (expand-file-name path)))

(defun denote-web-silo--canonical-key (path)
  "Return deduplication key for PATH without touching the filesystem."
  (let ((expanded (denote-web-silo--normalize-dir path)))
    (if (file-exists-p expanded)
        (file-name-as-directory (file-truename expanded))
      expanded)))

(defun denote-web-silo--primary-directories ()
  "Return configured primary Denote directories without creating them."
  (cond
   ((stringp denote-directory)
    (list (denote-web-silo--normalize-dir denote-directory)))
   ((and (listp denote-directory) (seq-every-p #'stringp denote-directory))
    (seq-map #'denote-web-silo--normalize-dir denote-directory))
   (t
    (seq-map #'denote-web-silo--normalize-dir (denote-directories)))))

(defun denote-web-silo--base-slug (path)
  "Return normalized basename slug for directory PATH."
  (let* ((trimmed (directory-file-name (expand-file-name path)))
         (base (downcase (or (file-name-nondirectory trimmed) "")))
         (slug (replace-regexp-in-string "[^a-z0-9]+" "-" base)))
    (setq slug (string-trim slug "-+"))
    (if (string-empty-p slug) "silo" slug)))

(defun denote-web-silo--hash-suffix (path length)
  "Return LENGTH hex characters of the SHA-256 digest for normalized PATH."
  (let ((normalized (denote-web-silo--normalize-dir path)))
    (substring (secure-hash 'sha256 normalized) 0 length)))

(defun denote-web-silo-slug (path &optional existing-ids)
  "Return a deterministic URL-safe slug for silo PATH.
When the basename slug collides with `denote-web-silo-default-id'
or a member of EXISTING-IDS, append a short SHA-256 suffix."
  (let* ((base (denote-web-silo--base-slug path))
         (reserved (cons denote-web-silo-default-id existing-ids)))
    (if (not (member base reserved))
        base
      (let ((len 6)
            (candidate (format "%s-%s" base (denote-web-silo--hash-suffix path 6))))
        (while (and (member candidate reserved) (< len 64))
          (setq len (min 64 (+ len 2)))
          (setq candidate (format "%s-%s" base (denote-web-silo--hash-suffix path len))))
        candidate))))

(defun denote-web-silo--short-label (path &optional disambiguate)
  "Return a display label for directory PATH.
When DISAMBIGUATE is non-nil, include up to three trailing segments."
  (let* ((trimmed (directory-file-name (expand-file-name path)))
         (parts (split-string trimmed "/" t)))
    (cond
     ((null parts) denote-web-silo-default-id)
     (disambiguate
      (string-join (seq-drop parts (max 0 (- (length parts) 3))) "/"))
     (t (car (last parts))))))

(defun denote-web-silo-upstream-path (silo)
  "Return matching entry from `denote-silo-directories' for SILO, or nil."
  (when (and (boundp 'denote-silo-directories)
             (listp denote-silo-directories))
    (let* ((root (plist-get silo :root))
           (key (and root (denote-web-silo--canonical-key root))))
      (when key
        (seq-find
         (lambda (entry)
           (and (stringp entry)
                (equal key (denote-web-silo--canonical-key entry))))
         denote-silo-directories)))))

(defun denote-web-silo--upstream-silo-p (root)
  "Return non-nil when ROOT is recognized by `denote-silo-path-is-silo-p'."
  (when (fboundp 'denote-silo-path-is-silo-p)
    (let ((unslashed (directory-file-name root)))
      (and (or (denote-silo-path-is-silo-p root)
               (denote-silo-path-is-silo-p unslashed))
           t))))

(defun denote-web-silo--candidate-roots (primary-dirs)
  "Return deduplicated secondary silo directory strings after PRIMARY-DIRS."
  (let* ((secondary (if denote-web-silo-directories
                        denote-web-silo-directories
                      (append (cdr primary-dirs)
                              (when (and (boundp 'denote-silo-directories)
                                         (listp denote-silo-directories))
                                denote-silo-directories))))
         (seen (make-hash-table :test #'equal))
         (result nil))
    (dolist (dir primary-dirs)
      (setf (map-elt seen (denote-web-silo--canonical-key dir)) t))
    (dolist (dir secondary)
      (when (and (stringp dir) (not (string-empty-p (string-trim dir))))
        (let* ((norm (denote-web-silo--normalize-dir dir))
               (key (denote-web-silo--canonical-key norm)))
          (unless (map-elt seen key)
            (setf (map-elt seen key) t)
            (push norm result)))))
    (nreverse result)))

(defun denote-web-silo--make-entry (id root default-p disambiguate)
  "Construct a silo metadata plist for ID and normalized ROOT.
DEFAULT-P marks the primary silo.  DISAMBIGUATE widens the label."
  (list :id id
        :label (denote-web-silo--short-label root disambiguate)
        :root root
        :default-p (and default-p t)
        :available-p (and (file-directory-p root) (file-readable-p root) t)
        :silo-p (denote-web-silo--upstream-silo-p root)))

(defun denote-web-silo-list ()
  "Return configured Denote silos as metadata plists.
When `denote-web-enable-silos' is nil, return only the default silo.
Missing or unreadable directories are marked `:available-p' nil and
never created."
  (let* ((primary-dirs (denote-web-silo--primary-directories))
         (primary (car primary-dirs)))
    (cond
     ((null primary) nil)
     ((not denote-web-enable-silos)
      (list (denote-web-silo--make-entry denote-web-silo-default-id primary t nil)))
     (t
      (let* ((secondary (denote-web-silo--candidate-roots primary-dirs))
             (all-roots (cons primary secondary))
             (slug-counts (make-hash-table :test #'equal))
             (used-ids (list denote-web-silo-default-id))
             (entries nil))
        (dolist (root all-roots)
          (let ((base (denote-web-silo--base-slug root)))
            (setf (map-elt slug-counts base)
                  (1+ (map-elt slug-counts base 0)))))
        (let* ((primary-base (denote-web-silo--base-slug primary))
               (primary-collide (> (map-elt slug-counts primary-base 0) 1)))
          (push (denote-web-silo--make-entry
                 denote-web-silo-default-id primary t primary-collide)
                entries))
        (dolist (root secondary)
          (let* ((base (denote-web-silo--base-slug root))
                 (collide (or (> (map-elt slug-counts base 0) 1)
                              (equal base denote-web-silo-default-id)))
                 (slug (denote-web-silo-slug
                        root (if collide (cons base used-ids) used-ids))))
            (push slug used-ids)
            (push (denote-web-silo--make-entry slug root nil collide) entries)))
        (nreverse entries))))))

(defun denote-web-silo-resolve (&optional id)
  "Resolve silo ID against the configured allowlist, or nil if unknown.
A nil, empty, or `denote-web-silo-default-id' ID returns the default silo."
  (let ((silos (denote-web-silo-list)))
    (cond
     ((or (null id)
          (and (stringp id) (string-empty-p id))
          (equal id denote-web-silo-default-id))
      (seq-find (lambda (silo) (plist-get silo :default-p)) silos))
     ((not denote-web-enable-silos) nil)
     (t (seq-find (lambda (silo) (equal id (plist-get silo :id))) silos)))))

(defun denote-web-silo-for-path (path)
  "Return the most specific configured silo containing PATH, or nil."
  (when (stringp path)
    (let ((candidates
           (seq-filter
            (lambda (silo)
              (let ((root (plist-get silo :root)))
                (and root (plist-get silo :available-p)
                     (file-in-directory-p path root))))
            (denote-web-silo-list))))
      (car (seq-sort-by (lambda (silo) (length (plist-get silo :root)))
                        #'> candidates)))))

(defun denote-web-silo-base-path (silo-id &optional prefix)
  "Return route base path for SILO-ID under mount PREFIX.
The default silo resolves to PREFIX without a trailing slash."
  (let ((clean (string-trim-right (or prefix "") "/+")))
    (if (or (null silo-id)
            (and (stringp silo-id) (string-empty-p silo-id))
            (equal silo-id denote-web-silo-default-id))
        clean
      (concat clean "/s/" silo-id))))

(provide 'denote-web-silo)
;;; denote-web-silo.el ends here
