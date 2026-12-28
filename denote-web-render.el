;;; denote-web-render.el --- Stable Denote links and HTML export -*- lexical-binding: t; -*-
;;; Commentary:
;; Export uses a private Org backend and never changes global link handlers.
;;; Code:
(require 'denote-web-index)
(require 'org)
(require 'ox-html)
(require 'url-util)
(require 'denote-web-markdown)

(defvar denote-web-render--cache (make-hash-table :test #'equal)
  "HTML cached by ID, path, mtime, size, and mount prefix.")
(defvar denote-web-render--prefix ""
  "Mount prefix used during the current export.")

(defun denote-web-render-resolve-target (target)
  "Resolve indexed ID, sequence, or legacy filename TARGET to an ID."
  (or (plist-get (denote-web-index-get target) :id)
      (map-elt denote-web-index--paths (expand-file-name target))
      (plist-get (denote-web-index-by-seq target) :id)
      (plist-get (seq-find
                  (lambda (note)
                    (equal target (file-name-nondirectory (plist-get note :path))))
                  (map-values denote-web-index--ids)) :id)))

(defun denote-web-render--heading-anchor (title)
  "Return a deterministic anchor for heading TITLE."
  (concat "heading-" (substring (secure-hash 'sha256 title) 0 16)))

(defun denote-web-render--search-anchor (id search)
  "Resolve SEARCH in indexed note ID to an exported heading anchor."
  (cond
   ((null search) "")
   ((string-prefix-p "#" search) (substring search 1))
   ((string-prefix-p "*" search)
    (let* ((heading (string-trim-left search "\\*+ *"))
           (anchor (denote-web-render--heading-anchor heading)))
      (when-let* ((note (denote-web-index-get id)))
        (with-temp-buffer
          (insert-file-contents (plist-get note :path))
          (delay-mode-hooks (org-mode))
          (catch 'found
            (org-map-entries
             (lambda ()
               (when (equal heading (org-get-heading t t t t))
                 (setq anchor (or (org-entry-get nil "CUSTOM_ID") anchor))
                 (throw 'found t)))))))
      anchor))
   (t search)))

(defun denote-web-render--export-buffer (path prefix)
  "Export buffer text from PATH with PREFIX, preserving text on fallback."
  (let ((original (buffer-string)))
    (condition-case err
        (cond
         ((equal "org" (file-name-extension path)) (denote-web-render--org prefix))
         ((member (downcase (or (file-name-extension path) "")) '("md" "markdown"))
          (denote-web-markdown-render prefix))
         (t (concat "<pre>" (org-html-encode-plain-text original) "</pre>")))
      (error
       (message "Denote web export fallback: %s" (error-message-string err))
       (concat "<pre>" (org-html-encode-plain-text original) "</pre>")))))

(defun denote-web-render-frontmatter (id)
  "Return Markdown front matter for indexed ID, or nil for other notes."
  (when-let* ((note (denote-web-index-get id))
              (path (plist-get note :path))
              (markdown (member (downcase (or (file-name-extension path) "")) '("md" "markdown"))))
    (with-temp-buffer
      (insert-file-contents path)
      (when-let* ((metadata (denote-web-render--markdown-frontmatter)))
        (list :format (plist-get metadata :format) :source (plist-get metadata :source))))))

(defun denote-web-render-invalidate-cache (&rest _metadata)
  "Invalidate dependent rendered links after an index change."
  (clrhash denote-web-render--cache))

(defun denote-web-render--link (link description info)
  "Export LINK with DESCRIPTION and INFO using stable Denote URLs."
  (if (equal (org-element-property :type link) "denote")
      (let* ((parts (split-string (org-element-property :path link) "::"))
             (id (car parts))
             (search (cadr parts))
             (anchor (denote-web-render--search-anchor id search)))
        (format "<a href=\"%s/n/%s%s\" data-denote-id=\"%s\">%s</a>"
                (org-html-encode-plain-text denote-web-render--prefix)
                (url-hexify-string id)
                (if (string-empty-p anchor) ""
                  (concat "#" (url-hexify-string anchor)))
                (org-html-encode-plain-text id)
                (or description
                    (org-html-encode-plain-text
                     (or (plist-get (denote-web-index-get id) :title) id)))))
    (org-html-link link description info)))

(defun denote-web-render--org (prefix)
  "Export the current Org buffer with mount PREFIX and Babel disabled."
  (denote-web-render-setup)
  (let ((denote-web-render--prefix prefix)
        (org-export-use-babel nil)
        (org-export-allow-bind-keywords nil))
    (org-mode)
    (let ((counts (make-hash-table :test #'equal)))
      (org-map-entries
       (lambda ()
         (unless (org-entry-get nil "CUSTOM_ID")
           (let* ((base (denote-web-render--heading-anchor (org-get-heading t t t t)))
                  (count (1+ (map-elt counts base 0))))
             (setf (map-elt counts base) count)
             (org-entry-put nil "CUSTOM_ID"
                            (if (= count 1) base (format "%s-%s" base count))))))))
    (org-export-as 'denote-web-html nil nil t
                   '(:with-toc nil :section-numbers nil))))

(defun denote-web-render-note (id &optional prefix)
  "Return HTML for indexed ID under mount PREFIX, caching disk versions."
  (let* ((note (or (denote-web-index-get id) (user-error "Unknown note: %s" id)))
         (path (plist-get note :path))
         (attributes (file-attributes path))
         (key (list path (file-attribute-modification-time attributes)
                    (file-attribute-size attributes) (or prefix "")))
         (cached (map-elt denote-web-render--cache id)))
    (if (equal key (car cached))
        (cdr cached)
      (with-temp-buffer
        (insert-file-contents path)
        (let ((html (denote-web-render--export-buffer path (or prefix ""))))
          (setf (map-elt denote-web-render--cache id) (cons key html))
          html)))))

;; The private backend is registered lazily on first export by the caller.
(defun denote-web-render-setup ()
  "Register the private HTML backend idempotently."
  (unless (org-export-get-backend 'denote-web-html)
    (org-export-define-derived-backend 'denote-web-html 'html
      :translate-alist '((link . denote-web-render--link)))))

(defun denote-web-render-backlinks (id)
  "Return indexed notes linking to ID."
  (seq-filter (lambda (note) (member id (plist-get note :links)))
              (map-values denote-web-index--ids)))

(defun denote-web-render-breadcrumbs (id)
  "Return sequence ancestors of note ID, ordered from root to parent."
  (let* ((note (denote-web-index-get id))
         (signature (plist-get note :sequence)))
    (seq-sort-by
     (lambda (ancestor) (length (denote-sequence-split (plist-get ancestor :sequence))))
     #'<
     (seq-filter
      (lambda (ancestor)
        (and (not (equal id (plist-get ancestor :id)))
             (not (string-empty-p (plist-get ancestor :sequence)))
             (denote-web-index-prefix-p (plist-get ancestor :sequence) signature)))
      (map-values denote-web-index--ids)))))

(defun denote-web-render--sequence-less-p (a b)
  "Compare sequence strings A and B naturally by component."
  (let ((pa (denote-sequence-split (or a "")))
        (pb (denote-sequence-split (or b ""))))
    (while (and pa pb (equal (car pa) (car pb)))
      (setq pa (cdr pa)
            pb (cdr pb)))
    (cond
     ((and (null pa) (null pb)) nil)
     ((null pa) t)
     ((null pb) nil)
     ((and (string-match-p "\\`[0-9]+\\'" (car pa))
           (string-match-p "\\`[0-9]+\\'" (car pb)))
      (< (string-to-number (car pa)) (string-to-number (car pb))))
     (t (string-lessp (car pa) (car pb))))))

(defun denote-web-render-series (id)
  "Return indexed notes in the same sequence family as ID, sorted naturally.
Uses component boundary matching so e.g. 7a1 never matches 7a10."
  (when-let* ((note (denote-web-index-get id))
              (signature (plist-get note :sequence))
              ((and (stringp signature) (not (string-empty-p signature))))
              (root (car (denote-sequence-split signature))))
    (sort
     (seq-filter
      (lambda (candidate)
        (let ((cand-sig (plist-get candidate :sequence)))
          (and (stringp cand-sig)
               (not (string-empty-p cand-sig))
               (denote-web-index-prefix-p root cand-sig))))
      (map-values denote-web-index--ids))
     (lambda (left right)
       (let ((ls (plist-get left :sequence))
             (rs (plist-get right :sequence)))
         (if (equal ls rs)
             (string-lessp (plist-get left :id) (plist-get right :id))
           (denote-web-render--sequence-less-p ls rs)))))))

(provide 'denote-web-render)
;;; denote-web-render.el ends here
