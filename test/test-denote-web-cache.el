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

(provide 'test-denote-web-cache)
;;; test-denote-web-cache.el ends here