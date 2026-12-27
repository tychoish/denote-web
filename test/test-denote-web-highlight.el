;;; test-denote-web-highlight.el --- Font-lock highlighter tests -*- lexical-binding: t; -*-
;;; Commentary:
;; Pure tests for semantic token highlighting without commonmark-gfm or
;; external processes.
;;; Code:
(require 'ert)
(require 'cl-lib)
(require 'dom)
(add-to-list 'load-path
             (expand-file-name ".." (file-name-directory (or load-file-name buffer-file-name))))
(require 'denote-web-highlight)
(require 'webx-dom)

(ert-deftest denote-web-highlight-elisp-tokens ()
  (let* ((nodes (denote-web-highlight-code
                 "(defun greet (name)\n  \"Say hi.\"\n  ;; comment\n  (message \"hi %s\" name))"
                 "elisp"))
         (html (webx-dom-render `(pre nil (code ((class . "language-elisp")) ,@nodes)))))
    (should (string-search "class=\"tok-kw\"" html))
    (should (string-search "class=\"tok-fn\"" html))
    (should (string-search "class=\"tok-str\"" html))
    (should (string-search "class=\"tok-cmt\"" html))))

(ert-deftest denote-web-highlight-python-tokens ()
  (let* ((nodes (denote-web-highlight-code
                 "def add(a, b):\n    # sum\n    return \"ok\"\n"
                 "python"))
         (html (webx-dom-render `(pre nil (code ((class . "language-python")) ,@nodes)))))
    (should (string-search "class=\"tok-kw\"" html))
    (should (string-search "class=\"tok-fn\"" html))
    (should (string-search "class=\"tok-str\"" html))
    (should (string-search "class=\"tok-cmt\"" html))))

(ert-deftest denote-web-highlight-unknown-language-and-escaping ()
  (let* ((nodes (denote-web-highlight-code "<script>alert(1)</script>" "nonexistent-lang"))
         (html (webx-dom-render `(pre nil (code ((class . "language-nonexistent-lang")) ,@nodes)))))
    (should (equal '("<script>alert(1)</script>") nodes))
    (should-not (string-search "<script>" html))
    (should (string-search "&lt;script&gt;alert(1)&lt;/script&gt;" html))))

(ert-deftest denote-web-highlight-blocks-updates-dom-safely ()
  (let* ((document (with-temp-buffer
                     (insert "<pre><code class=\"language-elisp\">(defun f () &lt;tag&gt; \"x\")</code></pre>"
                             "<pre><code class=\"language-unknown\">&lt;script&gt;bad&lt;/script&gt;</code></pre>"
                             "<pre><code>plain</code></pre>")
                     (libxml-parse-html-region (point-min) (point-max)))))
    (denote-web-highlight-blocks document)
    (let ((html (webx-dom-render (car (dom-by-tag document 'body)))))
      (should (string-search "class=\"tok-kw\"" html))
      (should (string-search "&lt;tag&gt;" html))
      (should (string-search "&lt;script&gt;bad&lt;/script&gt;" html))
      (should-not (string-search "<script>" html))
      (should (string-search "<code>plain</code>" html)))))

(ert-deftest denote-web-highlight-never-starts-a-process ()
  (cl-letf (((symbol-function 'call-process) (lambda (&rest _) (error "External process forbidden")))
            ((symbol-function 'call-process-region) (lambda (&rest _) (error "External process forbidden")))
            ((symbol-function 'make-process) (lambda (&rest _) (error "External process forbidden")))
            ((symbol-function 'start-process) (lambda (&rest _) (error "External process forbidden"))))
    (let* ((nodes (denote-web-highlight-code "(let ((x 1)) x)" "emacs-lisp"))
           (html (webx-dom-render `(pre nil (code ((class . "language-emacs-lisp")) ,@nodes)))))
      (should (string-search "class=\"tok-kw\"" html)))))

(provide 'test-denote-web-highlight)
;;; test-denote-web-highlight.el ends here
