;;; run-tests.el --- Isolated ERT entry point -*- lexical-binding: t; -*-
;;; Commentary:
;; Use only from an isolated batch process.
;;; Code:
(require 'ert)
(require 'seq)
(let ((directory (expand-file-name "../test" (file-name-directory (or load-file-name buffer-file-name)))))
  (seq-do #'load-file (directory-files directory t "\\`test-.*\\.el\\'")))
(ert-run-tests-batch-and-exit)
(provide 'run-tests)
;;; run-tests.el ends here
