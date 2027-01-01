;;; test-denote-web-cache.el --- Persistent cache and warmup tests -*- lexical-binding: t; no-byte-compile: t; -*-

;;; Commentary:
;; Tests round-trip disk cache persistence, corrupt file handling, and shard partitioning.

;;; Code:

(require 'ert)
(require 'denote-web-cache)

(ert-deftest denote-web-cache-round-trip-persistence ()
  (let ((dir (make-temp-file "denote-web-cache-" t))
        (denote-web-render--cache (make-hash-table :test #'equal)))
    (unwind-protect
        (progn
          (setf (map-elt denote-web-render--cache "20261227T100000")
                (cons '("/tmp/a.org" (0 0) 42 "/denote") "<p>Hello</p>"))
          (should (file-exists-p (denote-web-cache-save dir)))
          (clrhash denote-web-render--cache)
          (should (= 1 (denote-web-cache-load dir)))
          (should (equal "<p>Hello</p>"
                         (cdr (map-elt denote-web-render--cache "20261227T100000")))))
      (delete-directory dir t))))

(ert-deftest denote-web-cache-handles-corrupt-file ()
  (let ((dir (make-temp-file "denote-web-cache-bad-" t))
        (denote-web-render--cache (make-hash-table :test #'equal)))
    (unwind-protect
        (progn
          (write-region "(((not valid" nil (expand-file-name "render-cache.eld" dir) nil 'silent)
          (should (= 0 (denote-web-cache-load dir)))
          (should (= 0 (map-length denote-web-render--cache))))
      (delete-directory dir t))))

(ert-deftest denote-web-cache-partition-balances-shards ()
  (let ((shards (denote-web-cache--partition '(a b c d e f g) 3)))
    (should (= 3 (length shards)))
    (should (= 7 (apply #'+ (mapcar #'length shards))))
    (should (equal '(a d g) (car shards)))))

(ert-deftest denote-web-cache-disabled-when-dir-nil ()
  (let ((denote-web-cache-directory nil))
    (should-not (denote-web-cache-save nil))
    (should (= 0 (denote-web-cache-load nil)))))

(ert-deftest denote-web-cache-warmup-uses-sprite-worker ()
  (let* ((dir (make-temp-file "denote-web-cache-sprite-" t))
         (note-path (expand-file-name "20261227T110000--sprite.org" dir))
         (denote-web-cache-directory dir)
         (denote-web-render--cache (make-hash-table :test #'equal))
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-cache--active-workers nil)
         (captured-input nil)
         (completed nil)
         (cancelled nil))
    (unwind-protect
        (progn
          (write-region "hello" nil note-path nil 'silent)
          (setf (map-elt denote-web-index--ids "20261227T110000")
                (list :id "20261227T110000" :path note-path))
          (cl-letf (((symbol-function 'sprite-worker-run-async)
                     (lambda (_form cb &rest args)
                       (setq captured-input (plist-get args :input))
                       (let* ((entry (car captured-input))
                              (id (nth 0 entry))
                              (key (nth 2 entry)))
                         (funcall cb (list :status 'ok
                                           :value (list (cons id (cons key "<p>Warm</p>")))))
                         'fake-job)))
                    ((symbol-function 'sprite-worker-cancel)
                     (lambda (job) (push job cancelled))))
            (should (= 1 (denote-web-cache-warmup
                          "/denote" (lambda (n) (setq completed n)))))
            (should (= 1 completed))
            (should-not denote-web-cache--active-workers)
            (should (= 1 (length captured-input)))
            (should (equal "<p>Warm</p>"
                           (cdr (map-elt denote-web-render--cache "20261227T110000"))))
            (should (file-exists-p (expand-file-name "render-cache.eld" dir)))
            (setq denote-web-cache--active-workers '(live-job))
            (denote-web-cache-stop-workers)
            (should (equal '(live-job) cancelled))
            (should-not denote-web-cache--active-workers)))
      (delete-directory dir t))))

(ert-deftest denote-web-cache-stale-notes-span-silos-with-bare-id-keys ()
  (let* ((dir (make-temp-file "denote-web-cache-silos-" t))
         (a (expand-file-name "20261227T110001--a.org" dir))
         (b (expand-file-name "20261227T110002--b.org" dir))
         (denote-web-render--cache (make-hash-table :test #'equal))
         (denote-web-index--ids (make-hash-table :test #'equal)))
    (unwind-protect
        (progn
          (write-region "a" nil a nil 'silent)
          (write-region "b" nil b nil 'silent)
          (setf (map-elt denote-web-index--ids "20261227T110001")
                (list :id "20261227T110001" :path a :silo "default"))
          (setf (map-elt denote-web-index--ids "20261227T110002")
                (list :id "20261227T110002" :path b :silo "silo-b"))
          (let ((stale-ids (sort (mapcar (lambda (n) (plist-get n :id))
                                         (denote-web-cache--stale-notes "/denote"))
                                 #'string-lessp)))
            (should (equal '("20261227T110001" "20261227T110002") stale-ids)))
          (setf (map-elt denote-web-render--cache "20261227T110001")
                (cons (denote-web-cache--note-key
                       (map-elt denote-web-index--ids "20261227T110001") "/denote")
                      "<p>A</p>"))
          (should (equal '("20261227T110002")
                         (mapcar (lambda (n) (plist-get n :id))
                                 (denote-web-cache--stale-notes "/denote")))))
      (delete-directory dir t))))

(ert-deftest denote-web-cache-warmup-resolves-denote-links ()
  (let* ((dir (make-temp-file "denote-web-cache-links-" t))
         (root-path (expand-file-name "20261227T100000--root.org" dir))
         (child-path (expand-file-name "20261227T100001--child.org" dir))
         (denote-web-cache-directory nil)
         (denote-web-render--cache (make-hash-table :test #'equal))
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-cache--active-workers nil)
         (captured-form nil)
         (captured-input nil))
    (unwind-protect
        (progn
          (write-region "#+title: Root\nRoot body\n" nil root-path nil 'silent)
          (write-region "#+title: Child\n[[denote:20261227T100000][Root link]]\n"
                        nil child-path nil 'silent)
          (setf (map-elt denote-web-index--ids "20261227T100000")
                (list :id "20261227T100000" :path root-path
                      :title "Root" :silo "default"))
          (setf (map-elt denote-web-index--ids "20261227T100001")
                (list :id "20261227T100001" :path child-path
                      :title "Child" :silo "default"))
          (cl-letf (((symbol-function 'sprite-worker-run-async)
                     (lambda (form cb &rest args)
                       (setq captured-form form
                             captured-input (plist-get args :input))
                       (let ((denote-web-index--ids (make-hash-table :test #'equal))
                             (input captured-input))
                         (funcall cb (list :status 'ok
                                           :value (eval form `((input . ,input))))))
                       'fake-job)))
            (denote-web-cache-warmup "/denote")
            (should captured-form)
            (let ((html (cdr (map-elt denote-web-render--cache "20261227T100001"))))
              (should (stringp html))
              (should (string-search "data-denote-id=\"20261227T100000\"" html))
              (should-not (string-search "denote-unlinked-ref" html)))))
      (delete-directory dir t))))

(provide 'test-denote-web-cache)
;;; test-denote-web-cache.el ends here