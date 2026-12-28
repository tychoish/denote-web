;;; test-denote-web-render.el --- Export regression tests -*- lexical-binding: t; -*-
;;; Commentary:
;; All notes are temporary fixtures.
;;; Code:
(require 'ert)
(require 'denote-web-render)

(ert-deftest denote-web-render-links-babel-cache-and-rename ()
  (let* ((directory (make-temp-file "denote-web-render-" t))
         (denote-directory directory)
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-index--paths (make-hash-table :test #'equal))
         (denote-web-index--sequences (make-hash-table :test #'equal))
         (denote-web-render--cache (make-hash-table :test #'equal))
         (denote-web-after-index-update-functions nil)
         (file (expand-file-name "20261226T090000==7a--first__work.org" directory))
         (renamed (expand-file-name "20261226T090000==7b--renamed__work.org" directory))
         (sentinel (expand-file-name "executed" directory)))
    (unwind-protect
        (progn
          (write-region
           (concat "#+title: First\n[[denote:20261226T090000][Self]]\n"
                   "[[denote:20261226T090000::#custom][Custom]]\n"
                   "[[denote:20261226T090000::*Heading][Heading]]\n"
                   "* Heading\n* Custom heading\n:PROPERTIES:\n:CUSTOM_ID: stable-custom\n:END:\n#+begin_src emacs-lisp :exports results\n"
                   "(write-region \"bad\" nil " (prin1-to-string sentinel) ")\n"
                   "#+end_src\n") nil file nil 'silent)
          (denote-web-index-build)
          (let ((html (denote-web-render-note "20261226T090000" "/denote")))
            (should (string-match-p "href=\"/denote/n/20261226T090000\"" html))
            (should (string-match-p "href=\"/denote/n/20261226T090000#custom\"" html))
            (should (string-match-p "#heading-" html))
            (should-not (file-exists-p sentinel))
            (should (equal "stable-custom"
                           (denote-web-render--search-anchor "20261226T090000" "*Custom heading")))
            (should (eq html (denote-web-render-note "20261226T090000" "/denote"))))
          (rename-file file renamed)
          (denote-web-index-build)
          (should-not (denote-web-render-resolve-target "7a"))
          (should (equal "20261226T090000" (denote-web-render-resolve-target "7b")))
          (should (equal "20261226T090000"
                         (denote-web-render-resolve-target (file-name-nondirectory renamed))))
          (write-region "#+title: Changed\nUpdated body with more text\n" nil renamed nil 'silent)
          (should (string-match-p "Updated body"
                                  (denote-web-render-note "20261226T090000"))))
      (delete-directory directory t))))

(ert-deftest denote-web-render-duplicate-heading-anchors-are-unique ()
  (with-temp-buffer
    (insert "* Repeated\n* Repeated\n")
    (let ((html (denote-web-render--org "")))
      (should (string-match-p "heading-[a-f0-9]+-2" html)))))

(ert-deftest denote-web-render-series-orders-naturally-and-isolates-boundaries ()
  (let ((denote-web-index--ids (make-hash-table :test #'equal)))
    (dolist (note '((:id "a" :title "Root" :sequence "7")
                    (:id "b" :title "Branch A" :sequence "7a")
                    (:id "c" :title "Item 10" :sequence "7a10")
                    (:id "d" :title "Item 2" :sequence "7a2")
                    (:id "e" :title "Item 1" :sequence "7a1")
                    (:id "f" :title "Other 70" :sequence "70")
                    (:id "g" :title "Unseq" :sequence "")))
      (setf (map-elt denote-web-index--ids (plist-get note :id)) note))
    (let ((ids (mapcar (lambda (n) (plist-get n :id))
                       (denote-web-render-series "e"))))
      (should (equal '("a" "b" "e" "d" "c") ids)))
    (should-not (denote-web-render-series "g"))))

(provide 'test-denote-web-render)
;;; test-denote-web-render.el ends here
