;;; test-denote-web-fonts.el --- Typography contracts -*- lexical-binding: t; -*-
;;; Commentary:
;; Font requests and explicit nested typography do not depend on network access.
;;; Code:
(require 'ert)
(add-to-list 'load-path
             (expand-file-name ".." (file-name-directory (or load-file-name buffer-file-name))))
(require 'denote-web-ui)
(require 'webx-css)
(require 'dom)

(ert-deftest denote-web-font-head-families-and-fallbacks ()
  (let* ((head (denote-web-ui-font-head))
         (url (dom-attr (car (last head)) 'href))
         (manual (dom-attr (car (last (denote-web-ui-font-head t))) 'href)))
    (dolist (family '("Source+Code+Pro" "Source+Sans+3" "Source+Serif+4"))
      (should (string-search family url)))
    (should (string-search "display=swap" url))
    (should (string-search "Source+Code+Pro" manual))
    (should-not (string-search "Source+Serif+4" manual))
    (should (string-suffix-p ",serif" denote-web-ui-font-serif))
    (should (string-suffix-p ",monospace" denote-web-ui-font-mono))))

(ert-deftest denote-web-fonts-cover-nested-prose-and-code ()
  (let ((css (webx-css-render (denote-web-ui-styles))))
    (dolist (selector '(".denote-prose p" ".denote-prose h2" ".denote-prose td"
                        ".denote-prose a" ".denote-prose code *"
                        "#denote-app[data-font=sans]"))
      (should (string-search selector css)))
    (should (string-search "--denote-font-ui:var(--denote-font-serif)" css))
    (should (string-search "--denote-font-ui:var(--denote-font-sans)" css))
    (should (string-search "font-family:var(--denote-font-ui)" css))
    (should (string-search "font-family:var(--denote-font-mono)" css))))

(provide 'test-denote-web-fonts)
;;; test-denote-web-fonts.el ends here
