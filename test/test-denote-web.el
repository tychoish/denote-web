;;; test-denote-web.el --- Registration tests -*- lexical-binding: t; -*-
;;; Commentary:
;; Isolated tests; never start a listener or visit the user's notes.
;;; Code:
(require 'ert)
(require 'map)
(require 'denote-web)

(ert-deftest denote-web-register-mounts-without-starting-server ()
  (let ((directory (make-temp-file "denote-web-register-" t))
        (webx-apps-registry (make-hash-table :test #'eq))
        (webx-apps--server nil))
    (unwind-protect
        (let ((denote-directory directory))
          (denote-web-register)
          (should (equal (webx-app-prefix (webx-apps-get 'denote)) "/denote"))
          (should-not webx-apps--server)
          (should (= 200 (webx-response-status
                          (webx-dispatch (webx-app-routes (webx-apps-get 'denote))
                                         (webx-request-create :method 'GET :path "/"))))))
      (delete-directory directory t))))

(ert-deftest denote-web-stop-preserves-other-apps-and-server ()
  (let ((webx-apps-registry (make-hash-table :test #'eq))
        (webx-apps--server 'existing-server))
    (webx-apps-register 'other :prefix "/other")
    (denote-web-register)
    (webx-apps-unregister 'denote)
    (should-not (webx-apps-get 'denote))
    (should (webx-apps-get 'other))
    (should (eq webx-apps--server 'existing-server))))

(provide 'test-denote-web)
;;; test-denote-web.el ends here
