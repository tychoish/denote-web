;;; test-denote-web-markdown.el --- Markdown reader contracts -*- lexical-binding: t; -*-
;;; Commentary:
;; Temporary mixed-format notes rendered without any external commands.
;;; Code:
(require 'ert)
(require 'cl-lib)
(require 'dom)
(defvar native-comp-enable-subr-trampolines)
(add-to-list 'load-path (expand-file-name ".." (file-name-directory (or load-file-name buffer-file-name))))
(require 'denote-web-routes)

(ert-deftest denote-web-markdown-frontmatter-boundaries ()
  (dolist (entry '(("---" . "yaml") ("+++" . "toml")))
    (with-temp-buffer
      (insert (car entry) "\ntitle: Example\nextra: <literal>\n" (car entry) "\n\n# Body\n")
      (let ((frontmatter (denote-web-render--markdown-frontmatter)))
        (should (equal (plist-get frontmatter :format) (cdr entry)))
        (should (string-search "extra: <literal>" (plist-get frontmatter :source)))
        (should (string-prefix-p "\n# Body" (buffer-substring (plist-get frontmatter :end) (point-max)))))))
  (with-temp-buffer
    (insert "---\nUnclosed header\n# Body\n")
    (should-not (denote-web-render--markdown-frontmatter))))

(ert-deftest denote-web-markdown-mixed-format-reading-and-links ()
  (let* ((directory (make-temp-file "denote-markdown-" t))
         (denote-directory directory)
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-index--paths (make-hash-table :test #'equal))
         (denote-web-index--sequences (make-hash-table :test #'equal))
         (denote-web-render--cache (make-hash-table :test #'equal))
         (denote-web-after-index-update-functions nil)
         (markdown (expand-file-name "20261226T090001==7a1--markdown__work.md" directory))
         (org (expand-file-name "20261226T090000==7a--org__work.org" directory)))
    (unwind-protect
        (progn
          (with-temp-file org
            (insert "#+title: Org target\n[[denote:20261226T090001::*Markdown heading][Markdown]]\n* Custom\n:PROPERTIES:\n:CUSTOM_ID: custom\n:END:\n"))
          (with-temp-file markdown
            (insert "---\ntitle: \"Readable Markdown\"\ntags: [work]\nidentifier: \"20261226T090001\"\n---\n\n# Markdown heading\n\n**Strong text** [Org target](denote:20261226T090000::#custom)\n\n[Reference][org]\n\n[org]: denote:20261226T090000\n\n<denote:20261226T090000>\n\n<script>alert('bad')</script>\n"))
          (denote-web-index-build)
          (should (equal "Readable Markdown" (plist-get (denote-web-index-get "20261226T090001") :title)))
          (should (member "20261226T090000" (plist-get (denote-web-index-get "20261226T090001") :links)))
          (let* ((html (denote-web-render-note "20261226T090001" "/mounted"))
                 (document (with-temp-buffer (insert html) (libxml-parse-html-region (point-min) (point-max)))))
            (should (string-search "<strong>Strong text</strong>" html))
            (should (string-search "href=\"/mounted/n/20261226T090000#custom\"" html))
            (should (string-search "data-denote-id=\"20261226T090000\"" html))
            (should (dom-by-id document "markdown-heading"))
            (should (dom-by-id document (denote-web-render--heading-anchor "Markdown heading")))
            (should-not (dom-by-tag document 'script))
            (should-not (string-search "tags: [work]" html)))
          (let ((frontmatter (denote-web-render-frontmatter "20261226T090001")))
            (should (equal "yaml" (plist-get frontmatter :format)))
            (should (string-search "title:" (plist-get frontmatter :source)))))
      (delete-directory directory t))))

(ert-deftest denote-web-markdown-toml-and-duplicate-headings ()
  (with-temp-buffer
    (insert "+++\ntitle = \"TOML note\"\ntags = [\"work\"]\n+++\n\n# Repeated\n# Repeated\n\n- First item\n- Second item\n")
    (let* ((html (denote-web-render--export-buffer "example.md" "/notes"))
           (document (with-temp-buffer (insert html) (libxml-parse-html-region (point-min) (point-max))))
           (alias (denote-web-render--heading-anchor "Repeated")))
      (should (= 2 (length (dom-by-tag document 'li))))
      (should-not (string-search "title =" html))
      (should (dom-by-id document "repeated"))
      (should (dom-by-id document "repeated-1"))
      (should (dom-by-id document alias))
      (should (dom-by-id document (concat alias "-2"))))))

(ert-deftest denote-web-markdown-rendering-never-starts-a-process ()
  (let ((native-comp-enable-subr-trampolines nil))
    (with-temp-buffer
      (insert "# Native Markdown\n\n**Strong** and `code`\n")
      (cl-letf (((symbol-function 'call-process-region) (lambda (&rest _) (error "External converter forbidden")))
                ((symbol-function 'call-process) (lambda (&rest _) (error "External converter forbidden")))
                ((symbol-function 'executable-find) (lambda (&rest _) (error "External converter lookup forbidden"))))
        (let ((html (denote-web-render--export-buffer "example.md" "/notes")))
          (should (string-search "<strong>Strong</strong>" html))
          (should (string-search "<code>code</code>" html)))))))

(ert-deftest denote-web-markdown-anchor-collisions ()
  (with-temp-buffer
    (insert "# Foo!\n# Foo\n# Foo-1\n# Foo\n# "
            (denote-web-render--heading-anchor "Foo") "\n")
    (let* ((html (denote-web-markdown-render "/notes"))
           (document (with-temp-buffer (insert html) (libxml-parse-html-region (point-min) (point-max))))
           (ids (mapcar (lambda (node) (dom-attr node 'id))
                        (dom-search document (lambda (node) (and (consp node) (dom-attr node 'id)))))))
      (should (= (length ids) (length (delete-dups (copy-sequence ids)))))
      (should (dom-by-id document (denote-web-render--heading-anchor "Foo"))))))

(ert-deftest denote-web-markdown-backlinks-ignore-code-and-frontmatter ()
  (with-temp-buffer
    (insert "---\nexample: denote:20261226T090002\n---\n\n[Real](denote:20261226T090000)\n\n`denote:20261226T090001`\n\n```md\n[Not a link](denote:20261226T090003)\n```\n")
    (should (equal '("20261226T090000") (denote-web-markdown-links)))))

(ert-deftest denote-web-markdown-sanitizes-native-reader-urls ()
  (with-temp-buffer
    (insert "[Script](javascript:alert(1)) [File](file:///etc/passwd) [Safe](https://example.org)\n\n![Bad](data:image/svg+xml,evil) ![Good](https://example.org/image.png)\n")
    (let* ((html (denote-web-markdown-render "/notes"))
           (document (with-temp-buffer (insert html) (libxml-parse-html-region (point-min) (point-max)))))
      (should-not (string-search "javascript:" html))
      (should-not (string-search "file:///" html))
      (should-not (string-search "data:image" html))
      (should (seq-some (lambda (link) (equal "https://example.org" (dom-attr link 'href))) (dom-by-tag document 'a)))
      (should (seq-some (lambda (image) (equal "https://example.org/image.png" (dom-attr image 'src))) (dom-by-tag document 'img))))))

(ert-deftest denote-web-markdown-decodes-denote-fragments-once ()
  (let ((denote-web-index--ids (make-hash-table :test #'equal)))
    (with-temp-buffer
      (insert "[Heading](denote:20261226T090000::*Two%20Words)\n\n[Fragment](denote:20261226T090000#caf%C3%A9)\n")
      (let ((html (denote-web-markdown-render "/notes")))
        (should (string-search (concat "#" (denote-web-render--heading-anchor "Two Words")) html))
        (should (string-search "#caf%C3%A9" html))
        (should-not (string-search "%25" html))))))

(ert-deftest denote-web-markdown-gfm-and-local-render-options ()
  (let ((commonmark-gfm-html-include-default-css t)
        (commonmark-gfm-html-user-css "body{display:none}")
        (commonmark-gfm-html-include-mermaid-script t)
        (commonmark-gfm-html-render-mermaid-with-cli t)
        (native-comp-enable-subr-trampolines nil))
    (with-temp-buffer
      (insert "| Name | Value |\n| --- | --- |\n| Item | 0 |\n\n- [x] Done\n\n~~Old~~\n\n```mermaid\ngraph TD; A-->B;\n```\n")
      (cl-letf (((symbol-function 'call-process) (lambda (&rest _) (error "External renderer forbidden")))
                ((symbol-function 'make-process) (lambda (&rest _) (error "External renderer forbidden"))))
        (let* ((html (denote-web-markdown-render "/notes"))
               (document (with-temp-buffer (insert html) (libxml-parse-html-region (point-min) (point-max)))))
          (should (dom-by-tag document 'table))
          (should (dom-by-tag document 'del))
          (should (dom-by-tag document 'input))
          (should-not (dom-by-tag document 'script))
          (should-not (dom-by-tag document 'style)))))))

(provide 'test-denote-web-markdown)
;;; test-denote-web-markdown.el ends here
