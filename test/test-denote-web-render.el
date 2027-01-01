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

(ert-deftest denote-web-render-org-citation-drawer-extracted ()
  (let* ((directory (make-temp-file "denote-web-citation-" t))
         (denote-directory directory)
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-index--paths (make-hash-table :test #'equal))
         (denote-web-index--sequences (make-hash-table :test #'equal))
         (denote-web-render--cache (make-hash-table :test #'equal))
         (file (expand-file-name "20261227T120000--citation.org" directory)))
    (unwind-protect
        (progn
          (write-region
           (concat "#+title: Citation note\n\n"
                   ":CITATION:\n"
                   ":author: Slavoj Zizek\n"
                   ":cite-key: zizek2001\n"
                   ":link: http://lacan.com/replenin.htm\n"
                   ":END:\n\n"
                   "Body text here.\n")
           nil file nil 'silent)
          (denote-web-index-build)
          (let ((fm (denote-web-render-frontmatter "20261227T120000"))
                (html (denote-web-render-note "20261227T120000" "/denote")))
            (should (equal "citation" (plist-get fm :format)))
            (should (string-search ":author: Slavoj Zizek" (plist-get fm :source)))
            (should (string-search ":cite-key: zizek2001" (plist-get fm :source)))
            (should (string-search "Body text here." html))
            (should-not (string-search ":author:" html))
            (should-not (string-search ":cite-key:" html))))
      (delete-directory directory t))))

(ert-deftest denote-web-render-unresolvable-org-links ()
  (let* ((directory (make-temp-file "denote-web-unlinked-" t))
         (denote-directory directory)
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-index--paths (make-hash-table :test #'equal))
         (denote-web-index--sequences (make-hash-table :test #'equal))
         (denote-web-render--cache (make-hash-table :test #'equal))
         (file (expand-file-name "20261228T100000--links.org" directory)))
    (unwind-protect
        (progn
          (write-region
           (concat "#+title: Links\n"
                   "[[https://example.com][Web link]]\n"
                   "[[info:emacs#Top][Emacs info]]\n"
                   "[[file:/tmp/missing.org][Missing file]]\n"
                   "[[elisp:(message \"hi <there>\")][Run elisp]]\n"
                   "[[id:abc-123][Org ID]]\n"
                   "[[man:ls][Man page]]\n"
                   "[[mu4e:msgid:xyz@example][Email msg]]\n"
                   "[[denote:20990101T000000][Missing note]]\n"
                   "[[*No such heading][Broken heading]]\n"
                   "[[file:/tmp/raw.org]]\n")
           nil file nil 'silent)
          (denote-web-index-build)
          (let ((html (denote-web-render-note "20261228T100000" "/denote")))
            (should (string-match-p "<a href=\"https://example\\.com\">Web link</a>" html))
            (should (string-match-p "<a href=\"https://www\\.gnu\\.org/software/emacs/manual/html_mono/emacs\\.html#Top\">Emacs info</a>" html))
            (should (string-match-p "<span class=\"denote-unlinked-ref\" title=\"Not linkable on web (file): file:/tmp/missing\\.org\">Missing file</span>" html))
            (should (string-match-p "<span class=\"denote-unlinked-ref\" title=\"Not linkable on web (elisp): elisp:(message &quot;hi &lt;there&gt;&quot;)\">Run elisp</span>" html))
            (should (string-match-p "<span class=\"denote-unlinked-ref\" title=\"Not linkable on web (id): id:abc-123\">Org ID</span>" html))
            (should (string-match-p "<span class=\"denote-unlinked-ref\" title=\"Not linkable on web: man:ls\">Man page</span>" html))
            (should (string-match-p "<span class=\"denote-unlinked-ref\" title=\"Not linkable on web: mu4e:msgid:xyz@example\">Email msg</span>" html))
            (should (string-match-p "<span class=\"denote-unlinked-ref\" title=\"Unresolved Denote link: denote:20990101T000000\">Missing note</span>" html))
            (should (string-match-p "<span class=\"denote-unlinked-ref\" title=\"Unresolved internal link: \\*No such heading\">Broken heading</span>" html))
            (should (string-match-p "<span class=\"denote-unlinked-ref\" title=\"Not linkable on web (file): file:/tmp/raw\\.org\">file:/tmp/raw\\.org</span>" html))
            (should-not (string-search "[BROKEN LINK:" html))))
      (delete-directory directory t))))

(ert-deftest denote-web-render-silo-scoping-and-cross-silo-links ()
  (let* ((root (make-temp-file "dw-render-silo-" t))
         (silo-a (expand-file-name "silo-a" root))
         (silo-b (expand-file-name "silo-b" root))
         (denote-directory silo-a)
         (denote-web-enable-silos t)
         (denote-web-silo-directories (list silo-b))
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-index--paths (make-hash-table :test #'equal))
         (denote-web-index--sequences (make-hash-table :test #'equal))
         (denote-web-index--silo-sequences (make-hash-table :test #'equal))
         (denote-web-render--cache (make-hash-table :test #'equal))
         (denote-web-after-index-update-functions nil)
         (a-root (expand-file-name "20261226T090001==7--a-root.org" silo-a))
         (a-child (expand-file-name "20261226T090002==7a--a-child.org" silo-a))
         (b-root (expand-file-name "20261226T090003==7--b-root.org" silo-b))
         (b-child (expand-file-name "20261226T090004==7a--b-child.org" silo-b)))
    (unwind-protect
        (progn
          (make-directory silo-a t)
          (make-directory silo-b t)
          (write-region "#+title: A Root\n" nil a-root nil 'silent)
          (write-region "#+title: A Child\n[[denote:20261226T090001][A Root]]\n[[denote:20261226T090004][B Child]]\n"
                        nil a-child nil 'silent)
          (write-region "#+title: B Root\n" nil b-root nil 'silent)
          (write-region "#+title: B Child\n[[denote:20261226T090001][A Root from B]]\n"
                        nil b-child nil 'silent)
          (denote-web-index-build)
          ;; Bare ID cache key unchanged.
          (let ((html (denote-web-render-note "20261226T090002" "/denote")))
            (should (map-elt denote-web-render--cache "20261226T090002"))
            ;; Same-silo link omits data-denote-silo.
            (should (string-search
                     "<a href=\"/denote/n/20261226T090001\" data-denote-id=\"20261226T090001\">A Root</a>"
                     html))
            ;; Cross-silo link stays canonical /n/:id with data-denote-silo hint.
            (should (string-search
                     "<a href=\"/denote/n/20261226T090004\" data-denote-id=\"20261226T090004\" data-denote-silo=\"silo-b\">B Child</a>"
                     html)))
          ;; Backlinks, breadcrumbs, and series respect silo separation.
          (should (equal '("20261226T090002")
                         (mapcar (lambda (n) (plist-get n :id))
                                 (denote-web-render-backlinks "20261226T090001"))))
          (should (equal '("20261226T090004")
                         (mapcar (lambda (n) (plist-get n :id))
                                 (denote-web-render-backlinks "20261226T090001" "silo-b"))))
          (should (equal '("20261226T090001")
                         (mapcar (lambda (n) (plist-get n :id))
                                 (denote-web-render-breadcrumbs "20261226T090002"))))
          (should (equal '("20261226T090003")
                         (mapcar (lambda (n) (plist-get n :id))
                                 (denote-web-render-breadcrumbs "20261226T090004"))))
          (should (equal '("20261226T090001" "20261226T090002")
                         (mapcar (lambda (n) (plist-get n :id))
                                 (denote-web-render-series "20261226T090002"))))
          (should (equal '("20261226T090003" "20261226T090004")
                         (mapcar (lambda (n) (plist-get n :id))
                                 (denote-web-render-series "20261226T090004"))))
          (should (equal "20261226T090002"
                         (denote-web-render-resolve-target "7a" "default")))
          (should (equal "20261226T090004"
                         (denote-web-render-resolve-target "7a" "silo-b"))))
      (delete-directory root t))))

(provide 'test-denote-web-render)
;;; test-denote-web-render.el ends here
