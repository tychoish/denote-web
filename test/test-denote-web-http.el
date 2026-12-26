;;; test-denote-web-http.el --- Isolated HTTP integration -*- lexical-binding: t; -*-
;;; Commentary:
;; Own loopback listener, ephemeral port and temporary notes only.
;;; Code:
(require 'ert)
(require 'denote-web)

(defun test-denote-web-http--request (port path &optional method)
  "Return raw response from PORT at PATH using METHOD."
  (let* ((text "") (done nil)
         (process
          (make-network-process
           :name "denote-web-test-client" :host "127.0.0.1" :service port
           :coding 'binary
           :filter (lambda (_process chunk) (setq text (concat text chunk)))
           :sentinel (lambda (_process _event) (setq done t)))))
    (unwind-protect
        (progn
          (process-send-string process
                               (format "%s %s HTTP/1.1\r\nHost: 127.0.0.1:%d\r\nConnection: close\r\nContent-Length: 0\r\n\r\n"
                                       (or method "GET") path port))
          (let ((deadline (+ (float-time) 5)))
            (while (and (not done) (< (float-time) deadline))
              (accept-process-output process 0.05)))
          text)
      (when (process-live-p process) (delete-process process)))))

(ert-deftest denote-web-http-rename-stability-and-csrf ()
  (let* ((directory (make-temp-file "denote-web-http-" t))
         (denote-directory directory)
         (webx-apps-registry (make-hash-table :test #'eq))
         (webx-apps--server nil)
         (denote-web-index--ids (make-hash-table :test #'equal))
         (denote-web-index--paths (make-hash-table :test #'equal))
         (denote-web-index--sequences (make-hash-table :test #'equal))
         (denote-web-after-index-update-functions nil)
         (path (expand-file-name "20261226T090000==7a--old__work.org" directory))
         (denote-rename-confirmations nil)
         (denote-web-allow-mutations nil))
    (unwind-protect
        (progn
          (write-region "#+title: Old\nReadable body\n" nil path nil 'silent)
          (webx-apps-start :port 0 :mode 'local-only)
          (denote-web-start)
          (let ((port (webx-server-port webx-apps--server)))
            (should (string-match-p "HTTP/1.1 200 "
                                    (test-denote-web-http--request port "/denote/n/20261226T090000")))
            (denote-rename-file path "new" 'keep-current "7b" 'keep-current 'keep-current)
            (should (string-match-p "HTTP/1.1 200 "
                                    (test-denote-web-http--request port "/denote/n/20261226T090000")))
            (should (string-match-p "HTTP/1.1 302 "
                                    (test-denote-web-http--request port "/denote/seq/7b")))
            (should (string-match-p "HTTP/1.1 404 "
                                    (test-denote-web-http--request port "/denote/seq/7a")))
            (should (string-match-p "HTTP/1.1 200 "
                                    (test-denote-web-http--request port "/denote/api/index.json")))
            (should (string-match-p "HTTP/1.1 403 "
                                    (test-denote-web-http--request port "/denote/api/notes" "POST")))))
      (denote-web-stop)
      (webx-apps-stop)
      (seq-do (lambda (buffer)
                (when-let* ((file (buffer-file-name buffer)))
                  (when (file-in-directory-p file directory)
                    (with-current-buffer buffer (set-buffer-modified-p nil))
                    (kill-buffer buffer)))) (buffer-list))
      (delete-directory directory t))))

(provide 'test-denote-web-http)
;;; test-denote-web-http.el ends here
