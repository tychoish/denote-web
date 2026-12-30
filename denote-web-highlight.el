;;; denote-web-highlight.el --- Pure font-lock code highlighting -*- lexical-binding: t; -*-
;;; Commentary:
;; Self-contained Emacs font-lock highlighter producing DOM nodes with
;; semantic CSS token classes.  Never starts any external process.
;;; Code:
(require 'dom)
(require 'map)
(require 'subr-x)

(defconst denote-web-highlight-language-modes
  '(("elisp" . emacs-lisp-mode)
    ("emacs-lisp" . emacs-lisp-mode)
    ("lisp" . emacs-lisp-mode)
    ("python" . python-mode)
    ("py" . python-mode)
    ("sh" . sh-mode)
    ("bash" . sh-mode)
    ("shell" . sh-mode)
    ("zsh" . sh-mode)
    ("js" . js-mode)
    ("javascript" . js-mode)
    ("json" . js-json-mode)
    ("go" . go-mode)
    ("golang" . go-mode)
    ("rust" . rust-mode)
    ("rs" . rust-mode)
    ("css" . css-mode)
    ("html" . html-mode)
    ("xml" . xml-mode)
    ("c" . c-mode)
    ("yaml" . yaml-mode)
    ("yml" . yaml-mode)
    ("org" . org-mode)
    ("sql" . sql-mode)
    ("diff" . diff-mode)
    ("patch" . diff-mode)
    ("makefile" . makefile-mode)
    ("make" . makefile-mode))
  "Safe allowlist mapping lowercase language names to major mode symbols.")

(defconst denote-web-highlight-face-classes
  '((font-lock-keyword-face . "tok-kw")
    (font-lock-negation-char-face . "tok-kw")
    (font-lock-string-face . "tok-str")
    (font-lock-doc-face . "tok-str")
    (font-lock-comment-face . "tok-cmt")
    (font-lock-comment-delimiter-face . "tok-cmt")
    (font-lock-function-name-face . "tok-fn")
    (font-lock-function-call-face . "tok-fn")
    (font-lock-variable-name-face . "tok-var")
    (font-lock-variable-use-face . "tok-var")
    (font-lock-type-face . "tok-type")
    (font-lock-constant-face . "tok-const")
    (font-lock-number-face . "tok-num")
    (font-lock-builtin-face . "tok-builtin")
    (font-lock-preprocessor-face . "tok-preproc")
    (font-lock-warning-face . "tok-preproc"))
  "Mapping from Emacs font-lock face symbols to semantic CSS token classes.")

(defun denote-web-highlight--text (node)
  "Return NODE's descendant text across supported Emacs versions."
  (if (fboundp 'dom-inner-text)
      (dom-inner-text node)
    (with-suppressed-warnings ((obsolete dom-texts))
      (dom-texts node))))

(defun denote-web-highlight--face-class (face)
  "Return semantic CSS class for FACE, or nil if unmapped."
  (cond
   ((null face) nil)
   ((symbolp face) (map-elt denote-web-highlight-face-classes face))
   ((listp face)
    (let (result)
      (while (and face (not result))
        (let ((head (car face)))
          (when (symbolp head)
            (setq result (map-elt denote-web-highlight-face-classes head)))
          (setq face (cdr face))))
      result))
   (t nil)))

(defun denote-web-highlight-code (code language)
  "Highlight CODE string for LANGUAGE using Emacs font-lock.
Return a list of DOM children (plain strings and semantic `span' nodes).
Falls back to plain escaped text if LANGUAGE is unknown or unavailable."
  (let* ((key (downcase (string-trim (or language ""))))
         (mode (map-elt denote-web-highlight-language-modes key)))
    (if (not (and mode (fboundp mode)))
        (list code)
      (condition-case nil
          (with-temp-buffer
            (insert code)
            (delay-mode-hooks (funcall mode))
            (font-lock-mode 1)
            (let ((font-lock-verbose nil))
              (font-lock-ensure (point-min) (point-max)))
            (let ((pos (point-min))
                  (end (point-max))
                  nodes)
              (while (< pos end)
                (let* ((next (or (next-single-property-change pos 'face nil end) end))
                       (text (buffer-substring-no-properties pos next))
                       (class (denote-web-highlight--face-class
                               (get-text-property pos 'face))))
                  (push (if class
                            `(span ((class . ,class)) ,text)
                          text)
                        nodes)
                  (setq pos next)))
              (nreverse nodes)))
        (error (list code))))))

(defun denote-web-highlight-blocks (document)
  "Highlight every `<pre><code class=\"language-...\">' block in DOCUMENT."
  (dolist (pre (dom-by-tag document 'pre))
    (dolist (code (dom-by-tag pre 'code))
      (when-let* ((class (dom-attr code 'class))
                  (token (seq-find (lambda (cls) (string-prefix-p "language-" cls))
                                   (split-string class)))
                  (language (string-remove-prefix "language-" token))
                  ((not (string-empty-p language)))
                  (text (denote-web-highlight--text code)))
        (setcdr (cdr code) (denote-web-highlight-code text language)))))
  document)

(provide 'denote-web-highlight)
;;; denote-web-highlight.el ends here
