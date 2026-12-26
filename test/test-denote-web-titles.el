;;; test-denote-web-titles.el --- Human-readable note titles -*- lexical-binding: t; -*-
;;; Commentary:
;; Front-matter titles and links use reader-facing names, not filename slugs.
;;; Code:
(require 'ert)
(add-to-list 'load-path
             (expand-file-name ".." (file-name-directory (or load-file-name buffer-file-name))))
(require 'denote-web-render)

(ert-deftest denote-web-titles-frontmatter-and-fallback ()
  (let ((directory (make-temp-file "denote-readable-titles-" t)))
    (unwind-protect
        (let ((file (expand-file-name "20261226T090000--a-slug.org" directory)))
          (with-temp-file file (insert "#+title: A Human Title: Punctuation!\n\nBody.\n"))
          (should (equal "A Human Title: Punctuation!" (denote-web-index--title file)))
          (with-temp-file file (insert "Body without a title.\n"))
          (should (equal "a-slug" (denote-web-index--title file))))
      (delete-directory directory t))))

(ert-deftest denote-web-titles-unlabelled-links ()
  (let ((denote-web-index--ids (make-hash-table :test #'equal)))
    (setf (map-elt denote-web-index--ids "20261226T090000")
          '(:title "Readable & clear"))
    (with-temp-buffer
      (insert "[[denote:20261226T090000]]")
      (let ((html (denote-web-render--org "/denote")))
        (should (string-search ">Readable &amp; clear</a>" html))))))

(provide 'test-denote-web-titles)
;;; test-denote-web-titles.el ends here
