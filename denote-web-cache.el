;;; denote-web-cache.el --- Persistent cache and parallel warmup -*- lexical-binding: t; -*-

;;; Commentary:
;; Persists `denote-web-render--cache' to disk keyed by (path mtime size prefix)
;; and warms missing entries asynchronously across a pool of worker Emacs
;; processes without blocking the web server.  Static pre-render is deferred.

;;; Code:

(require 'cl-lib)
(require 'map)
(require 'seq)
(require 'denote-web-index)
(require 'denote-web-render)

(defcustom denote-web-cache-directory
  (expand-file-name "denote-web-cache" user-emacs-directory)
  "Directory for persistent render cache files, or nil to disable persistence."
  :type '(choice (const :tag "Disable" nil) directory)
  :group 'denote-web)

(defcustom denote-web-warmup-workers 4
  "Maximum number of parallel worker processes used for cache warm-up."
  :type 'integer
  :group 'denote-web)

(defvar denote-web-cache--active-workers nil
  "List of currently running warm-up worker processes.")

(defun denote-web-cache--file (&optional directory)
  "Return the cache file path inside DIRECTORY."
  (when-let* ((dir (or directory denote-web-cache-directory)))
    (expand-file-name "render-cache.eld" dir)))

(defun denote-web-cache--write-sexp (path value)
  "Atomically write VALUE as readable Emacs Lisp to PATH."
  (let ((dir (file-name-directory path)))
    (make-directory dir t)
    (let ((tmp (make-temp-file (expand-file-name ".cache-" dir))))
      (with-temp-file tmp
        (let ((print-length nil)
              (print-level nil)
              (print-circle nil))
          (prin1 value (current-buffer))))
      (rename-file tmp path t)
      path)))

(defun denote-web-cache--read-sexp (path)
  "Read Emacs Lisp data from PATH, returning nil on missing or corrupt files."
  (when (and path (file-readable-p path))
    (condition-case err
        (with-temp-buffer
          (insert-file-contents path)
          (read (current-buffer)))
      (error
       (message "Denote web: ignoring unreadable cache %s: %s"
                path (error-message-string err))
       nil))))

(defun denote-web-cache-save (&optional directory)
  "Persist `denote-web-render--cache' to DIRECTORY.
Returns the written file path, or nil when persistence is disabled or empty."
  (when (and (> (map-length denote-web-render--cache) 0))
    (when-let* ((path (denote-web-cache--file directory)))
      (let (alist)
        (map-do (lambda (id entry)
                  (push (cons id entry) alist))
                denote-web-render--cache)
        (denote-web-cache--write-sexp path alist)))))

(defun denote-web-cache-load (&optional directory)
  "Load persisted render cache from DIRECTORY into `denote-web-render--cache'.
Returns the number of loaded entries."
  (let* ((path (denote-web-cache--file directory))
         (data (denote-web-cache--read-sexp path))
         (loaded 0))
    (when (listp data)
      (dolist (pair data)
        (when (and (consp pair) (stringp (car pair))
                   (consp (cdr pair)) (stringp (cddr pair)))
          (setf (map-elt denote-web-render--cache (car pair)) (cdr pair))
          (setq loaded (1+ loaded)))))
    loaded))

(defun denote-web-cache--partition (items count)
  "Split ITEMS into at most COUNT balanced sublists."
  (let* ((n (max 1 (min count (length items))))
         (buckets (make-vector n nil))
         (idx 0))
    (dolist (item items)
      (let ((b (% idx n)))
        (aset buckets b (cons item (aref buckets b))))
      (setq idx (1+ idx)))
    (seq-filter #'identity (mapcar #'nreverse (append buckets nil)))))

(defun denote-web-cache--note-key (note prefix)
  "Return the cache validation key for NOTE under mount PREFIX."
  (let* ((path (plist-get note :path))
         (attributes (and path (file-attributes path))))
    (when attributes
      (list path (file-attribute-modification-time attributes)
            (file-attribute-size attributes) (or prefix "")))))

(defun denote-web-cache--stale-notes (prefix)
  "Return indexed notes missing from cache or stale under PREFIX."
  (seq-filter
   (lambda (note)
     (let* ((id (plist-get note :id))
            (key (denote-web-cache--note-key note prefix))
            (cached (map-elt denote-web-render--cache id)))
       (and key (not (equal key (car cached))))))
   (map-values denote-web-index--ids)))

(defun denote-web-cache--merge-shard (shard-path)
  "Merge rendered cache entries from SHARD-PATH into `denote-web-render--cache'."
  (let ((data (denote-web-cache--read-sexp shard-path))
        (merged 0))
    (when (listp data)
      (dolist (pair data)
        (when (and (consp pair) (stringp (car pair))
                   (consp (cdr pair)) (stringp (cddr pair)))
          (setf (map-elt denote-web-render--cache (car pair)) (cdr pair))
          (setq merged (1+ merged)))))
    merged))

(defun denote-web-cache-stop-workers ()
  "Terminate any active warm-up worker processes."
  (dolist (proc denote-web-cache--active-workers)
    (when (process-live-p proc)
      (delete-process proc)))
  (setq denote-web-cache--active-workers nil))

;;;###autoload
(defun denote-web-cache-warmup (&optional prefix on-complete)
  "Warm missing/stale render cache entries in parallel worker processes.
PREFIX defaults to `denote-web-prefix' or \"/denote\".  Calls ON-COMPLETE
with the total number of merged entries once all workers finish."
  (interactive)
  (let* ((mount (or prefix (and (boundp 'denote-web-prefix) denote-web-prefix) "/denote"))
         (stale (denote-web-cache--stale-notes mount))
         (total-merged 0))
    (if (null stale)
        (progn
          (when on-complete (funcall on-complete 0))
          0)
      (let* ((shards (denote-web-cache--partition stale denote-web-warmup-workers))
             (remaining (length shards))
             (emacs-bin (expand-file-name invocation-name invocation-directory))
             (load-dirs (seq-filter #'stringp
                                    (list (file-name-directory (or (locate-library "denote-web-render") ""))
                                          (file-name-directory (or (locate-library "webx-dom") ""))
                                          (file-name-directory (or (locate-library "commonmark-gfm") ""))
                                          (file-name-directory (or (locate-library "modus-themes") ""))
                                          (file-name-directory (or (locate-library "denote") ""))
                                          (file-name-directory (or (locate-library "denote-sequence") ""))))))
        (dolist (notes shards)
          (let* ((spec-file (make-temp-file "denote-web-warm-spec-" nil ".eld"))
                 (out-file (make-temp-file "denote-web-warm-out-" nil ".eld"))
                 (script-file (make-temp-file "denote-web-warm-run-" nil ".el"))
                 (entries (seq-map (lambda (n)
                                     (list (plist-get n :id)
                                           (plist-get n :path)
                                           (denote-web-cache--note-key n mount)))
                                   notes)))
            (denote-web-cache--write-sexp spec-file entries)
            (with-temp-file script-file
              (prin1
               `(progn
                  (require 'package)
                  (package-initialize)
                  (dolist (d ',(delete-dups load-dirs))
                    (when (and (stringp d) (file-directory-p d))
                      (add-to-list 'load-path d)))
                  (require 'denote-web-render)
                  (let ((spec (with-temp-buffer
                                (insert-file-contents ,spec-file)
                                (read (current-buffer))))
                        (out nil))
                    (dolist (entry spec)
                      (pcase-let ((`(,id ,path ,key) entry))
                        (when (and path (file-readable-p path))
                          (condition-case nil
                              (with-temp-buffer
                                (insert-file-contents path)
                                (let ((html (denote-web-render--export-buffer path ,mount)))
                                  (push (cons id (cons key html)) out)))
                            (error nil)))))
                    (with-temp-file ,out-file
                      (let ((print-length nil) (print-level nil) (print-circle nil))
                        (prin1 out (current-buffer))))))
               (current-buffer)))
            (let ((proc (make-process
                         :name "denote-web-warm-worker"
                         :buffer nil
                         :noquery t
                         :command (list emacs-bin "-Q" "--batch" "-l" script-file)
                         :sentinel
                         (lambda (process _event)
                           (when (memq (process-status process) '(exit signal))
                             (setq denote-web-cache--active-workers
                                   (delq process denote-web-cache--active-workers))
                             (unwind-protect
                                 (when (zerop (process-exit-status process))
                                   (setq total-merged
                                         (+ total-merged (denote-web-cache--merge-shard out-file))))
                               (ignore-errors (delete-file spec-file))
                               (ignore-errors (delete-file out-file))
                               (ignore-errors (delete-file script-file)))
                             (setq remaining (1- remaining))
                             (when (zerop remaining)
                               (denote-web-cache-save)
                               (message "Denote web: warm-up complete (%d note(s) cached across %d worker(s))"
                                        total-merged (length shards))
                               (when on-complete (funcall on-complete total-merged))))))))
              (push proc denote-web-cache--active-workers))))
        (length shards)))))

(provide 'denote-web-cache)
;;; denote-web-cache.el ends here