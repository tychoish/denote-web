;;; denote-web-index.el --- Warm Denote metadata index -*- lexical-binding: t; -*-
;;; Commentary:
;; Metadata is held in memory; note files remain the source of truth.
;; Denote identifiers stay globally unique across silos while sequences
;; and query views are separated by silo.
;;; Code:
(require 'denote)
(require 'denote-sequence)
(require 'map)
(require 'seq)
(require 'subr-x)
(require 'org-element)
(require 'denote-web-markdown)
(require 'denote-web-silo)
(require 'denote-web-journal)

(defvar denote-web-index--ids (make-hash-table :test #'equal)
  "Notes keyed by globally unique identifier.")
(defvar denote-web-index--sequences (make-hash-table :test #'equal)
  "Default-silo identifiers keyed by sequence; duplicates map to lists.")
(defvar denote-web-index--silo-sequences (make-hash-table :test #'equal)
  "Per-silo sequence maps: silo ID -> hash table of sequence -> ID list.")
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

(defun denote-web-index--journal-config-map (silos)
  "Return hash table mapping silo ID to resolved journal config for SILOS."
  (let ((table (make-hash-table :test #'equal)))
    (when denote-web-enable-journal
      (dolist (silo silos)
        (setf (map-elt table (plist-get silo :id))
              (denote-web-journal-config (plist-get silo :root)))))
    table))

(defun denote-web-index--silo-seq-table (silo-id &optional table)
  "Return sequence hash table for SILO-ID inside TABLE, creating if absent."
  (let* ((root (or table denote-web-index--silo-sequences))
         (seqs (map-elt root silo-id)))
    (unless seqs
      (setq seqs (make-hash-table :test #'equal))
      (setf (map-elt root silo-id) seqs))
    seqs))

(defun denote-web-index--record-sequence (silo-id signature id
                                                  &optional silo-seqs default-seqs)
  "Record ID under SIGNATURE for SILO-ID in SILO-SEQS and DEFAULT-SEQS."
  (unless (string-empty-p (or signature ""))
    (let ((bucket (denote-web-index--silo-seq-table silo-id silo-seqs)))
      (push id (map-elt bucket signature)))
    (when (equal silo-id denote-web-silo-default-id)
      (let ((dseqs (or default-seqs denote-web-index--sequences)))
        (push id (map-elt dseqs signature))))))

(defun denote-web-index--remove-sequence (silo-id signature id)
  "Remove ID from SIGNATURE for SILO-ID in sequence tables."
  (unless (string-empty-p (or signature ""))
    (when-let* ((bucket (map-elt denote-web-index--silo-sequences silo-id)))
      (let ((remaining (remove id (map-elt bucket signature))))
        (if remaining
            (setf (map-elt bucket signature) remaining)
          (map-delete bucket signature))))
    (when (equal silo-id denote-web-silo-default-id)
      (let ((remaining (remove id (map-elt denote-web-index--sequences signature))))
        (if remaining
            (setf (map-elt denote-web-index--sequences signature) remaining)
          (map-delete denote-web-index--sequences signature))))))

(defun denote-web-index--metadata (path id &optional silo-id journal-config)
  "Return cached or fresh metadata for PATH with identifier ID.
Optional SILO-ID tags the owning silo (defaults to
`denote-web-silo-default-id').  Optional JOURNAL-CONFIG avoids
recomputing journal detection rules during batch builds."
  (let* ((expanded (expand-file-name path))
         (silo (or silo-id denote-web-silo-default-id))
         (attributes (file-attributes path))
         (mtime (list (file-attribute-modification-time attributes)
                      (file-attribute-size attributes)))
         (tags (denote-retrieve-filename-keywords-as-list path))
         (is-journal (and denote-web-enable-journal
                          (denote-web-journal-note-p path tags journal-config)
                          t))
         (journal-date (when is-journal (denote-web-journal-entry-date id)))
         (cached (map-elt denote-web-index--ids id)))
    (if (and (equal (plist-get cached :path) expanded)
             (equal (plist-get cached :mtime) mtime)
             (equal (or (plist-get cached :silo) denote-web-silo-default-id) silo)
             (eq (not (null (plist-get cached :is-journal))) is-journal)
             (equal (plist-get cached :journal-date) journal-date))
        cached
      (list :id id
            :path expanded
            :title (denote-web-index--title path)
            :sequence (or (denote-retrieve-filename-signature path) "")
            :tags tags
            :mtime mtime
            :links (denote-web-index--links path)
            :silo silo
            :is-journal is-journal
            :journal-date journal-date))))

(defun denote-web-index--owner-for-path (path &optional silos journal-configs)
  "Return owning silo plist for PATH across SILOS and JOURNAL-CONFIGS."
  (when (stringp path)
    (let* ((all-silos (or silos (denote-web-silo-list)))
           (jconfigs (or journal-configs
                         (denote-web-index--journal-config-map all-silos)))
           (silo-matches
            (seq-filter
             (lambda (silo)
               (let ((root (plist-get silo :root)))
                 (and root (plist-get silo :available-p)
                      (file-in-directory-p path root))))
             all-silos))
           (silo-owner (car (seq-sort-by
                             (lambda (silo) (length (plist-get silo :root)))
                             #'> silo-matches))))
      (or silo-owner
          (when denote-web-enable-journal
            (seq-find
             (lambda (silo)
               (let* ((jcfg (map-elt jconfigs (plist-get silo :id)))
                      (jdir (plist-get jcfg :directory)))
                 (and jdir
                      (plist-get jcfg :external-p)
                      (plist-get jcfg :available-p)
                      (file-in-directory-p path jdir))))
             all-silos))))))

(defun denote-web-index--scan-directories (silos journal-configs)
  "Return list of (DIR . SILO) pairs to scan across SILOS and JOURNAL-CONFIGS."
  (let ((pairs nil))
    (dolist (silo silos)
      (when (plist-get silo :available-p)
        (push (cons (plist-get silo :root) silo) pairs))
      (when denote-web-enable-journal
        (let ((jcfg (map-elt journal-configs (plist-get silo :id))))
          (when (and (plist-get jcfg :external-p)
                     (plist-get jcfg :available-p))
            (push (cons (plist-get jcfg :directory) silo) pairs)))))
    (nreverse pairs)))

(defun denote-web-index--scan-files (dir)
  "Return candidate Denote note files inside DIR without creating DIR."
  (when (and (stringp dir) (file-directory-p dir))
    (let ((denote-directory dir))
      (denote-directory-files nil nil t nil t))))

(defun denote-web-index--index-file
    (path silos journal-configs ids paths sequences silo-sequences seen-paths)
  "Index single note file PATH into hash tables if unseen and owned.
Modifies IDS, PATHS, SEQUENCES, SILO-SEQUENCES, and SEEN-PATHS."
  (let ((expanded (expand-file-name path)))
    (unless (map-elt seen-paths expanded)
      (setf (map-elt seen-paths expanded) t)
      (when-let* ((owner (denote-web-index--owner-for-path
                          path silos journal-configs))
                  (id (and (file-regular-p path)
                           (denote-retrieve-filename-identifier path))))
        (let* ((silo-id (plist-get owner :id))
               (jcfg (map-elt journal-configs silo-id))
               (signature (denote-retrieve-filename-signature path))
               (note (denote-web-index--metadata path id silo-id jcfg)))
          (when-let* ((existing (map-elt ids id)))
            (error "Duplicate Denote identifier %s: %s and %s"
                   id (plist-get existing :path) expanded))
          (setf (map-elt ids id) note)
          (setf (map-elt paths expanded) id)
          (denote-web-index--record-sequence
           silo-id signature id silo-sequences sequences))))))

(defun denote-web-index-build (&rest _ignored)
  "Rebuild metadata from live Denote files and notify update listeners."
  (let* ((old (map-values denote-web-index--ids))
         (silos (denote-web-silo-list))
         (journal-configs (denote-web-index--journal-config-map silos))
         (scan-pairs (denote-web-index--scan-directories silos journal-configs))
         (ids (make-hash-table :test #'equal))
         (sequences (make-hash-table :test #'equal))
         (silo-sequences (make-hash-table :test #'equal))
         (paths (make-hash-table :test #'equal))
         (seen-paths (make-hash-table :test #'equal)))
    (dolist (pair scan-pairs)
      (dolist (path (denote-web-index--scan-files (car pair)))
        (denote-web-index--index-file
         path silos journal-configs ids paths sequences silo-sequences seen-paths)))
    (setq denote-web-index--ids ids)
    (setq denote-web-index--paths paths)
    (setq denote-web-index--sequences sequences)
    (setq denote-web-index--silo-sequences silo-sequences)
    (run-hook-with-args 'denote-web-after-index-update-functions
                        old (map-values ids))
    (map-values ids)))

(defun denote-web-index-get (id)
  "Return indexed metadata for immutable identifier ID."
  (map-elt denote-web-index--ids id))

(defun denote-web-index-notes (&optional silo include-journal)
  "Return indexed notes optionally scoped to SILO.
When `denote-web-enable-journal' is non-nil and INCLUDE-JOURNAL is nil,
unsequenced journal notes are excluded."
  (seq-filter
   (lambda (note)
     (let ((silo-match (or (null silo)
                           (eq silo 'all)
                           (equal silo (or (plist-get note :silo)
                                           denote-web-silo-default-id))))
           (journal-skip (and denote-web-enable-journal
                              (not include-journal)
                              (plist-get note :is-journal)
                              (string-empty-p (or (plist-get note :sequence) "")))))
       (and silo-match (not journal-skip))))
   (map-values denote-web-index--ids)))

(defun denote-web-index-silo-counts (silo-id)
  "Return plist `(:note-count N :journal-count J)' for SILO-ID."
  (let ((all (denote-web-index-notes silo-id t))
        (journal 0))
    (dolist (note all)
      (when (plist-get note :is-journal)
        (setq journal (1+ journal))))
    (list :note-count (length all) :journal-count journal)))

(defun denote-web-index-by-seq (sequence &optional silo)
  "Return metadata for unique SEQUENCE within SILO, or signal on ambiguity.
When SILO is nil, search the default sequence table."
  (let* ((table (if silo
                    (map-elt denote-web-index--silo-sequences silo)
                  denote-web-index--sequences))
         (ids (and table (map-elt table sequence))))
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
    (cons (car expression)
          (seq-map #'denote-web-index--normalize-filter (cdr expression))))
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

(defun denote-web-index-filter (expression &optional silo include-journal)
  "Return indexed notes matching filter EXPRESSION.
A string is a space-separated conjunction; lists are boolean ASTs.
Optional SILO and INCLUDE-JOURNAL scope the note set."
  (setq expression (denote-web-index-parse-filter expression))
  (seq-filter (lambda (note) (denote-web-index--matches-p note expression))
              (denote-web-index-notes silo include-journal)))

(defun denote-web-index-subtree (prefix &optional expression depth silo include-journal)
  "Return notes under PREFIX, retaining dimmed ancestors of filter matches.
EXPRESSION is a filter; DEPTH optionally limits component depth below PREFIX.
Optional SILO and INCLUDE-JOURNAL scope the note set."
  (when (and depth (not (and (integerp depth) (>= depth 0))))
    (user-error "Depth must be a nonnegative integer"))
  (let* ((base-depth (length (denote-sequence-split (or prefix ""))))
         (scoped (seq-filter
                  (lambda (note)
                    (denote-web-index-prefix-p prefix (plist-get note :sequence)))
                  (denote-web-index-notes silo include-journal)))
         (matches (seq-intersection
                   scoped (denote-web-index-filter expression silo include-journal)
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
  "Whether PATH is a regular note inside a configured silo or journal root."
  (and (stringp path) (file-regular-p path)
       (denote-retrieve-filename-identifier path)
       (denote-web-index--owner-for-path path)
       t))

(defun denote-web-index-update-path (path)
  "Refresh only PATH, preserving ID links and notifying listeners."
  (let* ((silos (denote-web-silo-list))
         (jconfigs (denote-web-index--journal-config-map silos))
         (owner (and (stringp path) (file-regular-p path)
                     (denote-retrieve-filename-identifier path)
                     (denote-web-index--owner-for-path path silos jconfigs))))
    (when owner
      (when-let* ((id (denote-retrieve-filename-identifier path)))
        (let* ((expanded (expand-file-name path))
               (silo-id (plist-get owner :id))
               (jcfg (map-elt jconfigs silo-id))
               (old (map-values denote-web-index--ids))
               (before (denote-web-index-get id))
               (note (denote-web-index--metadata path id silo-id jcfg))
               (sequence (plist-get note :sequence)))
          (when (and before
                     (not (equal (plist-get before :path) expanded))
                     (file-exists-p (plist-get before :path)))
            (user-error "Duplicate Denote identifier %s: %s and %s"
                        id (plist-get before :path) expanded))
          (when before
            (map-delete denote-web-index--paths (plist-get before :path))
            (denote-web-index--remove-sequence
             (or (plist-get before :silo) denote-web-silo-default-id)
             (plist-get before :sequence)
             id))
          (setf (map-elt denote-web-index--ids id) note)
          (setf (map-elt denote-web-index--paths expanded) id)
          (denote-web-index--record-sequence
           silo-id sequence id
           denote-web-index--silo-sequences
           denote-web-index--sequences)
          (unless (equal note before)
            (run-hook-with-args 'denote-web-after-index-update-functions
                                old (map-values denote-web-index--ids)))
          note)))))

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
             (denote-web-index--note-path-p buffer-file-name))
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
