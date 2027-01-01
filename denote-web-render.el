;;; denote-web-render.el --- Stable Denote links and HTML export -*- lexical-binding: t; -*-
;;; Commentary:
;; Export uses a private Org backend and never changes global link handlers.
;;; Code:
(require 'denote-web-index)
(require 'org)
(require 'ox-html)
(require 'url-util)
(require 'xml)
(require 'denote-web-markdown)

(defcustom denote-web-show-series 'when-tree-hidden
  "When to display the series navigation section in the reader footer.
`when-tree-hidden' hides the footer series while the tree sidebar is
visible so the note list is not duplicated.  `always' shows it
unconditionally, and `never' omits it."
  :type '(choice (const :tag "When tree is hidden" when-tree-hidden)
                 (const :tag "Always" always)
                 (const :tag "Never" never))
  :group 'denote-web)

(defvar denote-web-render--cache (make-hash-table :test #'equal)
  "HTML cached by ID, path, mtime, size, and mount prefix.")
(defvar denote-web-render--prefix ""
  "Mount prefix used during the current export.")
(defvar denote-web-render--current-silo nil
  "Silo ID of the note currently being exported.")
(defvar denote-web-render--extracted-drawer-begins nil
  "Buffer positions of leading Org drawers already moved to metadata.")

(defun denote-web-render-resolve-target (target &optional silo)
  "Resolve indexed ID, sequence, or legacy filename TARGET to an ID.
Optional SILO scopes sequence and filename resolution."
  (or (plist-get (denote-web-index-get target) :id)
      (map-elt denote-web-index--paths (expand-file-name target))
      (plist-get (denote-web-index-by-seq target silo) :id)
      (plist-get (seq-find
                  (lambda (note)
                    (equal target (file-name-nondirectory (plist-get note :path))))
                  (denote-web-index-notes silo t))
                 :id)))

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

(defun denote-web-render--export-buffer (path prefix &optional silo)
  "Export buffer text from PATH with PREFIX, preserving text on fallback.
Optional SILO identifies the source note's owning silo for cross-silo links."
  (let ((original (buffer-string))
        (denote-web-render--current-silo
         (or silo
             (when-let* ((id (map-elt denote-web-index--paths (expand-file-name path)))
                         (note (denote-web-index-get id)))
               (or (plist-get note :silo) denote-web-silo-default-id))
             denote-web-silo-default-id)))
    (condition-case err
        (cond
         ((equal "org" (file-name-extension path)) (denote-web-render--org prefix))
         ((member (downcase (or (file-name-extension path) "")) '("md" "markdown"))
          (denote-web-markdown-render prefix))
         (t (concat "<pre>" (org-html-encode-plain-text original) "</pre>")))
      (error
       (message "Denote web export fallback: %s" (error-message-string err))
       (concat "<pre>" (org-html-encode-plain-text original) "</pre>")))))

(defun denote-web-render--metadata-drawer-p (drawer)
  "Return non-nil when DRAWER is a metadata drawer suitable for extraction."
  (let* ((name (upcase (or (org-element-property :drawer-name drawer) "")))
         (cbegin (org-element-property :contents-begin drawer))
         (cend (org-element-property :contents-end drawer)))
    (and (not (equal name "LOGBOOK"))
         (not (equal name "PROPERTIES"))
         (or (equal name "CITATION")
             (and cbegin cend (< cbegin cend)
                  (let* ((raw (buffer-substring-no-properties cbegin cend))
                         (lines (seq-filter
                                 (lambda (line) (not (string-empty-p (string-trim line))))
                                 (split-string raw "\n"))))
                    (and lines
                         (seq-every-p
                          (lambda (line) (string-match-p org-property-re line))
                          lines))))))))

(defun denote-web-render--org-frontmatter ()
  "Read a leading metadata drawer in an Org buffer without modifying it.
Skips leading Org keywords, comments, property drawers, and blank lines.
Return a plist with :format, :source, and :begin, or nil when absent."
  (save-excursion
    (goto-char (point-min))
    (catch 'done
      (while (not (eobp))
        (skip-chars-forward " \t\n\r")
        (when (eobp) (throw 'done nil))
        (let* ((el (org-element-at-point))
               (type (org-element-type el)))
          (cond
           ((memq type '(keyword comment property-drawer))
            (goto-char (org-element-property :end el)))
           ((eq type 'drawer)
            (when (denote-web-render--metadata-drawer-p el)
              (let* ((name (downcase (org-element-property :drawer-name el)))
                     (cbegin (org-element-property :contents-begin el))
                     (cend (org-element-property :contents-end el))
                     (source (if (and cbegin cend (< cbegin cend))
                                 (string-trim-right
                                  (buffer-substring-no-properties cbegin cend))
                               "")))
                (throw 'done
                       (list :format name
                             :source source
                             :begin (org-element-property :begin el)))))
            (throw 'done nil))
           (t (throw 'done nil))))))))

(defun denote-web-render-frontmatter (id)
  "Return front matter or leading metadata drawer for indexed ID, or nil."
  (when-let* ((note (denote-web-index-get id))
              (path (plist-get note :path))
              (ext (downcase (or (file-name-extension path) ""))))
    (cond
     ((member ext '("md" "markdown"))
      (with-temp-buffer
        (insert-file-contents path)
        (when-let* ((metadata (denote-web-render--markdown-frontmatter)))
          (list :format (plist-get metadata :format)
                :source (plist-get metadata :source)))))
     ((equal ext "org")
      (with-temp-buffer
        (insert-file-contents path)
        (delay-mode-hooks (org-mode))
        (when-let* ((metadata (denote-web-render--org-frontmatter)))
          (list :format (plist-get metadata :format)
                :source (plist-get metadata :source))))))))

(defun denote-web-render-invalidate-cache (&rest _metadata)
  "Invalidate dependent rendered links after an index change."
  (clrhash denote-web-render--cache))

(defconst denote-web-render--web-link-types
  '("http" "https" "mailto" "tel")
  "Org link types that resolve directly to web-safe URLs.")

(defun denote-web-render--unlinked-ref (text tooltip)
  "Render non-web-linkable link TEXT with an escaped TOOLTIP."
  (format "<span class=\"denote-unlinked-ref\" title=\"%s\">%s</span>"
          (xml-escape-string tooltip)
          text))

(defun denote-web-render--denote-link (link description)
  "Export a `denote:' LINK with DESCRIPTION or render an unresolved ref."
  (let* ((raw (or (org-element-property :raw-link link)
                  (concat "denote:" (org-element-property :path link))))
         (parts (split-string (org-element-property :path link) "::"))
         (id (car parts))
         (search (cadr parts))
         (note (denote-web-index-get id)))
    (if note
        (let* ((anchor (denote-web-render--search-anchor id search))
               (target-silo (or (plist-get note :silo) denote-web-silo-default-id))
               (current-silo (or denote-web-render--current-silo
                                 denote-web-silo-default-id))
               (silo-attr (if (not (equal target-silo current-silo))
                              (format " data-denote-silo=\"%s\""
                                      (org-html-encode-plain-text target-silo))
                            "")))
          (format "<a href=\"%s/n/%s%s\" data-denote-id=\"%s\"%s>%s</a>"
                  (org-html-encode-plain-text denote-web-render--prefix)
                  (url-hexify-string id)
                  (if (string-empty-p anchor) ""
                    (concat "#" (url-hexify-string anchor)))
                  (org-html-encode-plain-text id)
                  silo-attr
                  (or description
                      (org-html-encode-plain-text
                       (or (plist-get note :title) id)))))
      (denote-web-render--unlinked-ref
       (or description (org-html-encode-plain-text id))
       (format "Unresolved Denote link: %s" raw)))))

(defun denote-web-render--link (link description info)
  "Export LINK with DESCRIPTION and INFO using stable Denote URLs.
Links that cannot resolve to a web URL render with a tooltip."
  (let* ((type (org-element-property :type link))
         (raw (or (org-element-property :raw-link link)
                  (concat type ":" (org-element-property :path link))))
         (fallback-text (or description (org-html-encode-plain-text raw))))
    (cond
     ((equal type "denote")
      (denote-web-render--denote-link link description))
     ((member type denote-web-render--web-link-types)
      (org-html-link link description info))
     ((equal type "info")
      (let ((rendered (condition-case nil
                          (org-html-link link description info)
                        (error nil))))
        (if (and rendered (string-match-p "<a [^>]*href=\"https?://" rendered))
            rendered
          (denote-web-render--unlinked-ref
           fallback-text
           (format "Not linkable on web (%s): %s" type raw)))))
     ((member type '("fuzzy" "custom-id" "coderef" "radio"))
      (let ((rendered (condition-case nil
                          (org-html-link link description info)
                        (error nil))))
        (if (and rendered (not (string-prefix-p "[BROKEN LINK:" rendered)))
            rendered
          (denote-web-render--unlinked-ref
           fallback-text
           (if (string-match-p "\\`[a-zA-Z][a-zA-Z0-9+.-]*:" raw)
               (format "Not linkable on web: %s" raw)
             (format "Unresolved internal link: %s" raw))))))
     (t
      (denote-web-render--unlinked-ref
       fallback-text
       (format "Not linkable on web (%s): %s" type raw))))))

(defun denote-web-render--drawer (drawer contents info)
  "Suppress leading metadata DRAWER already moved to the metadata pane.
Other drawers fall back to `org-html-drawer' with CONTENTS and INFO."
  (if (memq (org-element-property :begin drawer)
            denote-web-render--extracted-drawer-begins)
      ""
    (org-html-drawer drawer contents info)))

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
    (let* ((fm (denote-web-render--org-frontmatter))
           (denote-web-render--extracted-drawer-begins
            (when fm (list (plist-get fm :begin)))))
      (org-export-as 'denote-web-html nil nil t
                     '(:with-toc nil :section-numbers nil :with-broken-links mark)))))

(defun denote-web-render-note (id &optional prefix)
  "Return HTML for indexed ID under mount PREFIX, caching disk versions."
  (let* ((note (or (denote-web-index-get id) (user-error "Unknown note: %s" id)))
         (path (plist-get note :path))
         (silo (or (plist-get note :silo) denote-web-silo-default-id))
         (attributes (file-attributes path))
         (key (list path (file-attribute-modification-time attributes)
                    (file-attribute-size attributes) (or prefix "")))
         (cached (map-elt denote-web-render--cache id)))
    (if (equal key (car cached))
        (cdr cached)
      (with-temp-buffer
        (insert-file-contents path)
        (let ((html (denote-web-render--export-buffer path (or prefix "") silo)))
          (setf (map-elt denote-web-render--cache id) (cons key html))
          html)))))

;; The private backend is registered lazily on first export by the caller.
(defun denote-web-render-setup ()
  "Register the private HTML backend idempotently."
  (unless (org-export-get-backend 'denote-web-html)
    (org-export-define-derived-backend 'denote-web-html 'html
      :translate-alist '((link . denote-web-render--link)
                         (drawer . denote-web-render--drawer)))))

(defun denote-web-render--scope-silo (id &optional silo)
  "Return effective silo filter for note ID given optional SILO."
  (or silo
      (when-let* ((note (denote-web-index-get id)))
        (plist-get note :silo))
      denote-web-silo-default-id))

(defun denote-web-render-backlinks (id &optional silo)
  "Return indexed notes linking to ID within SILO (defaults to ID's silo)."
  (let ((scope (denote-web-render--scope-silo id silo)))
    (seq-filter (lambda (note) (member id (plist-get note :links)))
                (denote-web-index-notes scope t))))

(defun denote-web-render-breadcrumbs (id &optional silo)
  "Return sequence ancestors of note ID in SILO, from root to parent."
  (let* ((note (denote-web-index-get id))
         (signature (plist-get note :sequence))
         (scope (denote-web-render--scope-silo id silo)))
    (seq-sort-by
     (lambda (ancestor) (length (denote-sequence-split (plist-get ancestor :sequence))))
     #'<
     (seq-filter
      (lambda (ancestor)
        (and (not (equal id (plist-get ancestor :id)))
             (not (string-empty-p (plist-get ancestor :sequence)))
             (denote-web-index-prefix-p (plist-get ancestor :sequence) signature)))
      (denote-web-index-notes scope t)))))

(defun denote-web-render-series (id &optional silo)
  "Return indexed notes in the same sequence family as ID within SILO.
Uses `denote-sequence-sort-sequences' and component boundary matching so
e.g. 7a1 never matches 7a10."
  (when-let* ((note (denote-web-index-get id))
              (signature (plist-get note :sequence))
              ((and (stringp signature) (not (string-empty-p signature))))
              (root (car (denote-sequence-split signature)))
              (scope (denote-web-render--scope-silo id silo))
              (family (seq-filter
                       (lambda (candidate)
                         (let ((cand-sig (plist-get candidate :sequence)))
                           (and (stringp cand-sig)
                                (not (string-empty-p cand-sig))
                                (denote-web-index-prefix-p root cand-sig))))
                       (denote-web-index-notes scope t))))
    (let ((ordered-seqs (denote-sequence-sort-sequences
                         (delete-dups (seq-map (lambda (n) (plist-get n :sequence)) family))))
          (ranks (make-hash-table :test #'equal))
          (idx 0))
      (dolist (seq ordered-seqs)
        (setf (map-elt ranks seq) idx)
        (setq idx (1+ idx)))
      (sort
       family
       (lambda (left right)
         (let ((ls (plist-get left :sequence))
               (rs (plist-get right :sequence)))
           (if (equal ls rs)
               (string-lessp (plist-get left :id) (plist-get right :id))
             (< (map-elt ranks ls) (map-elt ranks rs)))))))))

(provide 'denote-web-render)
;;; denote-web-render.el ends here
