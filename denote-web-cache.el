;;; denote-web-cache.el --- Persistent cache and parallel warmup -*- lexical-binding: t; -*-

;;; Commentary:
;; Persists `denote-web-render--cache' to disk keyed by (path mtime size prefix)
;; and warms missing entries asynchronously across a pool of worker Emacs
;; processes without blocking the web server.  Static pre-render is deferred.

;;; Code:

(require 'cl-lib)
(require 'map)
(require 'seq)
(require 'sprite-worker)
(require 'denote-web-index)
(require 'denote-web-render)

(defcustom denote-web-cache-directory
  (expand-file-name "denote-web-cache" user-emacs-directory)
  "Directory for persistent render cache files, or nil to disable persistence."
  :type '(choice (const :tag "Disable" nil) directory)
  :group 'denote-web)

(defcustom denote-web-warmup-workers 2
  "Maximum number of parallel sprite worker processes for cache warm-up."
  :type 'integer
  :group 'denote-web)

(defvar denote-web-cache--active-workers nil
  "List of currently running `sprite-worker' jobs.")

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

(defun denote-web-cache--merge-entries (data)
  "Merge alist DATA of (ID KEY . HTML) entries into `denote-web-render--cache'.
Returns the number of merged entries."
  (let ((merged 0))
    (when (listp data)
      (dolist (pair data)
        (when (and (consp pair) (stringp (car pair))
                   (consp (cdr pair)) (stringp (cddr pair)))
          (setf (map-elt denote-web-render--cache (car pair)) (cdr pair))
          (setq merged (1+ merged)))))
    merged))

(defun denote-web-cache-stop-workers ()
  "Terminate any active warm-up sprite worker jobs."
  (dolist (worker denote-web-cache--active-workers)
    (ignore-errors (sprite-worker-cancel worker)))
  (setq denote-web-cache--active-workers nil))

(defun denote-web-cache--load-dirs ()
  "Return unique existing directories needed by warm-up workers."
  (delete-dups
   (seq-filter (lambda (dir) (and (stringp dir) (file-directory-p dir)))
               (mapcar (lambda (lib)
                         (when-let* ((path (locate-library lib)))
                           (file-name-directory path)))
                       '("denote-web-render" "denote-web-index"
                         "denote-web-silo" "denote-web-journal"
                         "webx-dom" "commonmark-gfm"
                         "modus-themes" "denote" "denote-sequence")))))

(defun denote-web-cache--index-snapshot ()
  "Return readable alist of minimal note metadata for warm-up link resolution."
  (let (alist)
    (map-do (lambda (id note)
              (push (cons id (list :id id
                                   :path (plist-get note :path)
                                   :title (plist-get note :title)
                                   :silo (plist-get note :silo)))
                    alist))
            denote-web-index--ids)
    alist))

(defun denote-web-cache--render-loop-form (entries-sym mount)
  "Build an isolated Elisp form rendering ENTRIES-SYM under MOUNT."
  `(let ((out nil))
     (dolist (entry ,entries-sym)
       (pcase-let ((`(,id ,path ,key . ,rest) entry))
         (when (and path (file-readable-p path))
           (condition-case nil
               (with-temp-buffer
                 (insert-file-contents path)
                 (let ((html (denote-web-render--export-buffer
                              path ,mount (car rest))))
                   (push (cons id (cons key html)) out)))
             (error nil)))))
     out))

(defun denote-web-cache--spawn-sprite-worker
    (entries mount load-dirs finish-fn &optional index-snapshot)
  "Run warm-up ENTRIES for MOUNT via `sprite-worker-run-async'.
LOAD-DIRS are passed to the child `load-path'.  INDEX-SNAPSHOT seeds
`denote-web-index--ids' so `denote:' links resolve during warm-up.
Calls FINISH-FN with the number of merged entries when the worker settles."
  (let (job settled)
    (setq job
          (sprite-worker-run-async
           `(progn
              (unless (locate-library "denote-web-render")
                (require 'package)
                (package-initialize))
              (require 'denote-web-index)
              (require 'denote-web-render)
              (dolist (pair ',index-snapshot)
                (setf (map-elt denote-web-index--ids (car pair)) (cdr pair)))
              ,(denote-web-cache--render-loop-form 'input mount))
           (lambda (outcome)
             (setq settled t)
             (setq denote-web-cache--active-workers
                   (delq job denote-web-cache--active-workers))
             (let ((merged (if (eq (plist-get outcome :status) 'ok)
                               (denote-web-cache--merge-entries
                                (plist-get outcome :value))
                             (message "Denote web: sprite warm-up worker failed: %s"
                                      (or (plist-get outcome :error)
                                          (plist-get outcome :kind)))
                             0)))
               (funcall finish-fn merged)))
           :name "denote-web-warm-worker"
           :load-path load-dirs
           :input entries
           :timeout 120
           :catch-errors t
           :on-cancel (lambda ()
                        (setq settled t)
                        (setq denote-web-cache--active-workers
                              (delq job denote-web-cache--active-workers)))))
    (unless settled
      (push job denote-web-cache--active-workers))
    job))

;;;###autoload
(defun denote-web-cache-warmup (&optional prefix on-complete)
  "Warm missing or stale render cache entries via `sprite-worker-run-async'.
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
             (load-dirs (denote-web-cache--load-dirs))
             (index-snapshot (denote-web-cache--index-snapshot))
             (finish (lambda (merged)
                       (setq total-merged (+ total-merged merged))
                       (setq remaining (1- remaining))
                       (when (zerop remaining)
                         (denote-web-cache-save)
                         (message "Denote web: warm-up complete (%d note(s) cached across %d worker(s))"
                                  total-merged (length shards))
                         (when on-complete (funcall on-complete total-merged))))))
        (dolist (notes shards)
          (let ((entries (seq-map (lambda (n)
                                    (list (plist-get n :id)
                                          (plist-get n :path)
                                          (denote-web-cache--note-key n mount)
                                          (plist-get n :silo)))
                                  notes)))
            (denote-web-cache--spawn-sprite-worker
             entries mount load-dirs finish index-snapshot)))
        (length shards)))))

(provide 'denote-web-cache)
;;; denote-web-cache.el ends here