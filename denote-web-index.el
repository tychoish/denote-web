;;; denote-web-index.el --- Warm Denote metadata index -*- lexical-binding: t; -*-
;;; Commentary:
;; Metadata is held in memory; note files remain the source of truth.
;;; Code:
(require 'denote)
(require 'denote-sequence)
(require 'map)
(require 'seq)
(require 'subr-x)
(require 'org-element)
(require 'denote-web-markdown)

(defvar denote-web-index--ids (make-hash-table :test #'equal)
  "Notes keyed by identifier.")
(defvar denote-web-index--sequences (make-hash-table :test #'equal)
  "Identifiers keyed by sequence; duplicate sequences map to lists.")
(defvar denote-web-index--paths (make-hash-table :test #'equal)
  "Identifiers keyed by absolute path.")
(defvar denote-web-after-index-update-functions nil
  "Functions called with old and new metadata lists after an update.")
(defconst denote-web-index--hooks
  '(denote-after-new-note-hook
    denote-tree-after-rename-functions denote-tree-after-reseq-functions
    denote-tree-after-swap-functions denote-tree-after-lint-fix-functions)
  "Denote lifecycle hooks used to refresh metadata.")

(defun denote-web-index--links (path)
  "Read Denote link targets from note PATH."
  (with-temp-buffer
    (insert-file-contents path)
    (cond
     ((member (downcase (or (file-name-extension path) "")) '("md" "markdown"))
      (denote-web-markdown-links))
     ((equal (file-name-extension path) "org")
      (delay-mode-hooks (org-mode))
      (delq nil
            (org-element-map (org-element-parse-buffer) 'link
              (lambda (link)
                (when (equal (org-element-property :type link) "denote")
                  (car (split-string (org-element-property :path link) "::")))))))
     (t
      (let ((targets nil)
            (re (concat "denote:" denote-date-identifier-regexp)))
        (goto-char (point-min))
        (while (re-search-forward re nil t)
          (when-let* ((id (denote-extract-id-from-string (match-string 0))))
            (push id targets)))
        (delete-dups targets))))))

(defun denote-web-index--title (path)
  "Return PATH's front-matter title, falling back to its filename title."
  (let* ((type (denote-filetype-heuristics path))
         (title (when type (denote-retrieve-front-matter-title-value path type))))
    (if (and (stringp title) (not (string-empty-p title)))
        title
      (denote-retrieve-filename-title path))))

(defun denote-web-index--metadata (path id)
  "Return cached or fresh metadata for PATH with identifier ID."
  (let* ((attributes (file-attributes path))
         (mtime (list (file-attribute-modification-time attributes)
                      (file-attribute-size attributes)))
         (cached (map-elt denote-web-index--ids id)))
    (if (and (equal (plist-get cached :path) (expand-file-name path))
             (equal (plist-get cached :mtime) mtime))
        cached
      (list :id id :path (expand-file-name path)
            :title (denote-web-index--title path)
            :sequence (or (denote-retrieve-filename-signature path) "")
            :tags (denote-retrieve-filename-keywords-as-list path)
            :mtime mtime :links (denote-web-index--links path)))))

(defun denote-web-index-build (&rest _ignored)
  "Rebuild metadata from live Denote files and notify update listeners."
  (let ((old (map-values denote-web-index--ids))
        (ids (make-hash-table :test #'equal))
        (sequences (make-hash-table :test #'equal))
        (paths (make-hash-table :test #'equal)))
    (seq-do
     (lambda (path)
       (when-let* ((inside (denote-web-index--note-path-p path))
                   (id (denote-retrieve-filename-identifier path)))
         (let* ((signature (denote-retrieve-filename-signature path))
                (note (denote-web-index--metadata path id)))
           (when (map-elt ids id)
             (error "Duplicate Denote identifier: %s" id))
           (setf (map-elt ids id) note)
           (setf (map-elt paths (expand-file-name path)) id)
           (unless (string-empty-p signature)
             (push id (map-elt sequences signature))))))
     (denote-directory-files nil nil t nil t))
    (setq denote-web-index--ids ids)
    (setq denote-web-index--paths paths)
    (setq denote-web-index--sequences sequences)
    (run-hook-with-args 'denote-web-after-index-update-functions
                        old (map-values ids))
    (map-values ids)))

(defun denote-web-index-get (id)
  "Return indexed metadata for immutable identifier ID."
  (map-elt denote-web-index--ids id))

(defun denote-web-index-by-seq (sequence)
  "Return metadata for unique SEQUENCE, or signal on ambiguity."
  (let ((ids (map-elt denote-web-index--sequences sequence)))
    (when (cdr ids)
      (user-error "Duplicate sequence signature: %s" sequence))
    (denote-web-index-get (car ids))))

(defun denote-web-index-prefix-p (prefix sequence)
  "Whether PREFIX comprises whole leading components of SEQUENCE."
  (let ((parts (denote-sequence-split (or prefix "")))
        (candidate (denote-sequence-split (or sequence ""))))
    (equal parts (seq-take candidate (length parts)))))

(defun denote-web-index--matches-p (note expression)
  "Match NOTE against declarative boolean filter EXPRESSION."
  (pcase expression
    ('nil t)
    ((pred stringp)
     (cond
      ((string-prefix-p "+" expression)
       (member (substring expression 1) (plist-get note :tags)))
      ((string-prefix-p "-" expression)
       (not (member (substring expression 1) (plist-get note :tags))))
      ((string-prefix-p "seq:" expression)
       (denote-web-index-prefix-p (substring expression 4)
                                  (plist-get note :sequence)))
      (t (member expression (plist-get note :tags)))))
    (`(tags . ,specs)
     (seq-reduce
      (lambda (matched spec)
        (let* ((minus (string-prefix-p "-" spec))
               (tag (string-remove-prefix "+" (string-remove-prefix "-" spec))))
          (if (member tag (plist-get note :tags)) (not minus) matched)))
      specs (and specs (string-prefix-p "-" (car specs)))))
    (`(and . ,terms)
     (seq-every-p (lambda (term) (denote-web-index--matches-p note term)) terms))
    (`(or . ,terms)
     (seq-some (lambda (term) (denote-web-index--matches-p note term)) terms))
    (`(not ,term) (not (denote-web-index--matches-p note term)))
    (_ (user-error "Invalid Denote filter: %S" expression))))

(defun denote-web-index--normalize-filter (expression)
  "Normalize declarative filter EXPRESSION without evaluating it."
  (cond
   ((null expression) nil)
   ((stringp expression) expression)
   ((symbolp expression) (symbol-name expression))
   ((and (proper-list-p expression) (memq (car expression) '(and or not tags)))
    (when (and (eq (car expression) 'not) (/= (length expression) 2))
      (user-error "not requires exactly one filter"))
    (cons (car expression) (seq-map #'denote-web-index--normalize-filter (cdr expression))))
   (t (user-error "Invalid Denote filter: %S" expression))))

(defun denote-web-index-parse-filter (expression)
  "Parse string or AST EXPRESSION into a validated filter tree."
  (if (not (stringp expression))
      (denote-web-index--normalize-filter expression)
    (let ((text (string-trim expression)))
      (if (not (string-prefix-p "(" text))
          (cons 'and (split-string text "[[:space:]]+" t))
        (condition-case err
            (let* ((read-circle nil)
                   (parsed (read-from-string text)))
              (unless (string-empty-p (string-trim (substring text (cdr parsed))))
                (user-error "Unexpected text after filter"))
              (denote-web-index--normalize-filter (car parsed)))
          (error (user-error "Invalid filter: %s" (error-message-string err))))))))

(defun denote-web-index-filter (expression)
  "Return indexed notes matching filter EXPRESSION.
A string is a space-separated conjunction; lists are boolean ASTs."
  (setq expression (denote-web-index-parse-filter expression))
  (seq-filter (lambda (note) (denote-web-index--matches-p note expression))
              (map-values denote-web-index--ids)))

(defun denote-web-index-subtree (prefix &optional expression depth)
  "Return notes under PREFIX, retaining dimmed ancestors of filter matches.
EXPRESSION is a filter; DEPTH optionally limits component depth below PREFIX."
  (when (and depth (not (and (integerp depth) (>= depth 0))))
    (user-error "Depth must be a nonnegative integer"))
  (let* ((base-depth (length (denote-sequence-split (or prefix ""))))
         (scoped (seq-filter
                  (lambda (note)
                    (denote-web-index-prefix-p prefix (plist-get note :sequence)))
                  (map-values denote-web-index--ids)))
         (matches (seq-intersection scoped (denote-web-index-filter expression)
                                    #'equal)))
    (thread-last scoped
      (seq-filter
       (lambda (note)
         (and (or (null depth)
                  (<= (length (denote-sequence-split (plist-get note :sequence)))
                      (+ base-depth depth)))
              (or (member note matches)
                  (and (not (string-empty-p (plist-get note :sequence)))
              (seq-some
               (lambda (match)
                 (denote-web-index-prefix-p (plist-get note :sequence)
                                            (plist-get match :sequence)))
               matches))))))
      (seq-map (lambda (note)
                 (plist-put (copy-sequence note) :dimmed
                            (not (member note matches))))))))

(defun denote-web-index--note-path-p (path)
  "Whether PATH is a regular note inside a configured Denote directory."
  (and (stringp path) (file-regular-p path)
       (denote-retrieve-filename-identifier path)
       (seq-some (lambda (root) (file-in-directory-p path root)) (denote-directories))))

(defun denote-web-index-update-path (path)
  "Refresh only PATH, preserving ID links and notifying listeners."
  (when (denote-web-index--note-path-p path)
    (when-let* ((id (denote-retrieve-filename-identifier path)))
      (let* ((old (map-values denote-web-index--ids))
             (before (denote-web-index-get id))
             (note (denote-web-index--metadata path id))
             (sequence (plist-get note :sequence)))
        (when (and before (not (equal (plist-get before :path) (expand-file-name path)))
                   (file-exists-p (plist-get before :path)))
          (user-error "Duplicate Denote identifier: %s" id))
        (when before
          (map-delete denote-web-index--paths (plist-get before :path))
          (let* ((previous (plist-get before :sequence))
                 (remaining (remove id (map-elt denote-web-index--sequences previous))))
            (if remaining
                (setf (map-elt denote-web-index--sequences previous) remaining)
              (map-delete denote-web-index--sequences previous))))
        (setf (map-elt denote-web-index--ids id) note)
        (setf (map-elt denote-web-index--paths (expand-file-name path)) id)
        (unless (string-empty-p sequence)
          (push id (map-elt denote-web-index--sequences sequence)))
        (unless (equal note before)
          (run-hook-with-args 'denote-web-after-index-update-functions
                              old (map-values denote-web-index--ids)))
        note))))

(defun denote-web-index--renamed (_old-id _id _title _keywords _signature path)
  "Refresh the renamed note at PATH after Denote's rename operation."
  (denote-web-index-update-path path))

(defun denote-web-index--tree-updated (&rest arguments)
  "Refresh existing note paths found in tree hook ARGUMENTS."
  (let ((paths (seq-filter (lambda (value)
                            (and (stringp value) (file-name-absolute-p value)
                                 (file-regular-p value)))
                          (flatten-tree arguments))))
    (if paths
        (seq-do #'denote-web-index-update-path (delete-dups paths))
      (denote-web-index-build))))

(defun denote-web-index--after-save ()
  "Refresh metadata after saving a Denote note in a configured directory."
  (when (and buffer-file-name
             (denote-retrieve-filename-identifier buffer-file-name)
             (seq-some (lambda (root) (file-in-directory-p buffer-file-name root))
                       (denote-directories)))
    (denote-web-index-update-path buffer-file-name)))

(defun denote-web-index-install-hooks ()
  "Install metadata refresh hooks idempotently."
  (add-hook 'denote-after-rename-functions #'denote-web-index--renamed)
  (add-hook 'after-save-hook #'denote-web-index--after-save)
  (seq-do (lambda (hook) (add-hook hook #'denote-web-index--tree-updated))
          denote-web-index--hooks))

(defun denote-web-index-remove-hooks ()
  "Remove metadata refresh hooks."
  (remove-hook 'denote-after-rename-functions #'denote-web-index--renamed)
  (remove-hook 'after-save-hook #'denote-web-index--after-save)
  (seq-do (lambda (hook) (remove-hook hook #'denote-web-index--tree-updated))
          denote-web-index--hooks))

(provide 'denote-web-index)
;;; denote-web-index.el ends here
