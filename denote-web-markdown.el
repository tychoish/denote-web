;;; denote-web-markdown.el --- Native CommonMark rendering -*- lexical-binding: t; -*-
;;; Commentary:
;; commonmark-gfm supplies native CommonMark/GFM parsing.  This adapter
;; owns Denote front matter, stable links and heading identities.
;;; Code:
(require 'cl-lib)
(require 'denote)
(require 'dom)
(require 'map)
(require 'subr-x)
(require 'url-util)
(require 'webx-dom)
(require 'commonmark-gfm)
(require 'denote-web-highlight)

(declare-function denote-web-render--heading-anchor "denote-web-render" (title))
(declare-function denote-web-render--search-anchor "denote-web-render" (id search))
(declare-function denote-web-index-get "denote-web-index" (id))

(defun denote-web-render--markdown-frontmatter ()
  "Read a leading YAML/TOML front-matter block without modifying the buffer.
Skips leading Org-style `#+key: value' lines and blank lines before the
delimiter.  Return :format, :source and :end, or nil for absent/unclosed
delimiters."
  (save-excursion
    (goto-char (point-min))
    (while (looking-at "\\(?:#\\+[A-Za-z0-9_-]+:.*\\|[ \t]*\\)\n")
      (goto-char (match-end 0)))
    (when (looking-at "\\(---\\|\\+\\+\\+\\)[ \t]*$")
      (let* ((delimiter (match-string 1))
             (format (if (equal delimiter "---") "yaml" "toml"))
             (start (progn (forward-line 1) (point))))
        (when (re-search-forward (concat "^" (regexp-quote delimiter) "[ \t]*$") nil t)
          (let ((source (string-trim-right (buffer-substring-no-properties start (match-beginning 0)))))
            (forward-line 1)
            (list :format format :source source :end (point))))))))

(defun denote-web-markdown--text (node)
  "Return NODE's descendant text across supported Emacs versions."
  (if (fboundp 'dom-inner-text)
      (dom-inner-text node)
    (with-suppressed-warnings ((obsolete dom-texts))
      (dom-texts node))))

(defun denote-web-markdown--headings (document)
  "Give DOCUMENT headings readable fragments and stable Org-compatible aliases."
  (let ((used (make-hash-table :test #'equal))
        (counts (make-hash-table :test #'equal))
        (headings (dom-search document
                              (lambda (node)
                                (and (consp node)
                                     (memq (dom-tag node) '(h1 h2 h3 h4 h5 h6))))))
        aliases)
    ;; Reserve every stable alias before allocating readable IDs.  A heading
    ;; can itself be named like another heading's hash alias.
    (dolist (heading headings)
      (let* ((base (denote-web-render--heading-anchor
                    (denote-web-markdown--text heading)))
             (count (1+ (map-elt counts base 0)))
             (alias (if (= count 1) base (format "%s-%d" base count))))
        (setf (map-elt counts base) count)
        (setf (map-elt used alias) t)
        (push (cons heading alias) aliases)))
    (dolist (pair (nreverse aliases))
      (let* ((heading (car pair))
             (title (denote-web-markdown--text heading))
             (slug (downcase (replace-regexp-in-string "[^[:alnum:]_ -]" "" title)))
             (slug (replace-regexp-in-string "[[:space:]]+" "-" (string-trim slug)))
             (slug (if (string-empty-p slug) "section" slug))
             (id slug) (suffix 0))
        (while (map-elt used id)
          (setq suffix (1+ suffix) id (format "%s-%d" slug suffix)))
        (setf (map-elt used id) t)
        (dom-set-attribute heading 'id id)
        (dom-add-child-before heading `(span ((id . ,(cdr pair)))))))))

(defun denote-web-markdown--ast ()
  "Parse the current Markdown body, excluding front matter."
  (let* ((frontmatter (denote-web-render--markdown-frontmatter))
         (source (buffer-substring-no-properties
                  (or (plist-get frontmatter :end) (point-min)) (point-max))))
    (commonmark-gfm-parse source '(:gfm t))))

(defun denote-web-markdown--walk (node function)
  "Visit NODE and its descendants with FUNCTION."
  (funcall function node)
  (dolist (child (commonmark-gfm-node-children node))
    (denote-web-markdown--walk child function)))

(defun denote-web-markdown--denote-id-end (rest sep-pos hash-pos)
  "Return index where the Denote identifier ends inside REST."
  (cond
   ((and sep-pos hash-pos) (min sep-pos hash-pos))
   (sep-pos sep-pos)
   (hash-pos hash-pos)
   (t (length rest))))

(defun denote-web-markdown--parse-denote-destination (destination)
  "Parse a `denote:' DESTINATION into (ID . SEARCH), or nil.
Uses `denote-extract-id-from-string' so identifier syntax stays owned
by Denote."
  (when (and (stringp destination) (string-prefix-p "denote:" destination))
    (let* ((rest (substring destination (length "denote:")))
           (sep-pos (string-search "::" rest))
           (hash-pos (string-search "#" rest))
           (id-end (denote-web-markdown--denote-id-end rest sep-pos hash-pos))
           (id-part (substring rest 0 id-end))
           (id (denote-extract-id-from-string id-part)))
      (when (and id (equal id id-part))
        (cons id (cond
                  ((and sep-pos (= id-end sep-pos))
                   (substring rest (+ sep-pos 2)))
                  ((and hash-pos (= id-end hash-pos))
                   (substring rest hash-pos))))))))

(defun denote-web-markdown-links ()
  "Return Denote IDs from actual Markdown links in the current buffer.
Code examples and front matter do not create backlinks."
  (let (targets)
    (denote-web-markdown--walk
     (denote-web-markdown--ast)
     (lambda (node)
       (when (eq (commonmark-gfm-node-type node) 'link)
         (when-let* ((parsed (denote-web-markdown--parse-denote-destination
                              (commonmark-gfm-node-attr node 'destination))))
           (push (car parsed) targets)))))
    (delete-dups targets)))

(defun denote-web-markdown--target (destination prefix)
  "Resolve Denote DESTINATION to an ID and web URL under PREFIX."
  (when-let* ((parsed (denote-web-markdown--parse-denote-destination destination)))
    (let* ((id (car parsed))
           (search (cdr parsed))
           (anchor (denote-web-render--search-anchor
                    id (when search
                         (decode-coding-string (url-unhex-string search) 'utf-8)))))
      (list :id id :href (concat prefix "/n/" id
                                 (unless (string-empty-p anchor)
                                   (concat "#" (url-hexify-string anchor))))))))

(defun denote-web-markdown--links (document prefix)
  "Annotate native note anchors in DOCUMENT under mount PREFIX."
  (let ((base (concat prefix "/n/")))
    (dolist (link (dom-by-tag document 'a))
      (when-let* ((href (dom-attr link 'href))
                  (native (string-prefix-p base href))
                  (target (denote-web-markdown--target
                           (concat "denote:" (substring href (length base))) prefix)))
        (let* ((id (plist-get target :id))
               (title (plist-get (denote-web-index-get id) :title)))
          (dom-set-attribute link 'data-denote-id id)
          (when (and title (member (denote-web-markdown--text link)
                                   (list id (concat "denote:" id))))
            (setcdr (cdr link) (list title))))))))

(defun denote-web-markdown--safe-urls (document)
  "Remove unsafe link/image URLs from DOCUMENT before either reader uses it.
Check schemes after removing whitespace/control characters.  Relative
URLs are allowed.  Do not rely on the upstream renderer's URL filter."
  (dolist (spec '((a href ("http:" "https:" "mailto:" "tel:"))
                  (img src ("http:" "https:"))))
    (dolist (node (dom-by-tag document (car spec)))
      (when-let* ((value (dom-attr node (cadr spec)))
                  (normalized (replace-regexp-in-string "[[:space:][:cntrl:]]" "" value)))
        (when (and (string-match "\\`[[:alpha:]][[:alnum:]+.-]*:" normalized)
                   (not (member (downcase (match-string 0 normalized)) (nth 2 spec))))
          (dom-remove-attribute node (cadr spec)))))))

(defun denote-web-markdown-render (prefix)
  "Render current Markdown buffer natively with stable links under PREFIX.
Front matter is exposed separately.  Raw HTML is escaped and unsafe URL
schemes are disabled by the adapter; no process is started."
  (let ((ast (denote-web-markdown--ast))
        (commonmark-gfm-html-safe-mode t)
        (commonmark-gfm-html-include-default-css nil)
        (commonmark-gfm-html-user-css nil)
        (commonmark-gfm-html-include-mermaid-script nil)
        (commonmark-gfm-html-render-mermaid-with-cli nil))
    (denote-web-markdown--walk
     ast
     (lambda (node)
       (when (eq (commonmark-gfm-node-type node) 'link)
         (when-let* ((target (denote-web-markdown--target
                             (commonmark-gfm-node-attr node 'destination) prefix)))
           (commonmark-gfm-node-set-attr node 'destination (plist-get target :href))))))
    (let ((document (with-temp-buffer
                      (insert (commonmark-gfm-html-render ast))
                      (libxml-parse-html-region (point-min) (point-max)))))
      (denote-web-markdown--headings document)
      (denote-web-markdown--links document prefix)
      (denote-web-markdown--safe-urls document)
      (denote-web-highlight-blocks document)
      (webx-dom-render `(div ((class . "denote-markdown"))
                             ,@(dom-children (car (dom-by-tag document 'body))))))))

(provide 'denote-web-markdown)
;;; denote-web-markdown.el ends here
