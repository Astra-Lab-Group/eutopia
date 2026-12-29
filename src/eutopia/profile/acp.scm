;;; (eutopia profile acp) - a deployment an orchestrating agent drives.
;;;
;;; The core bundle already carries the harness and the protocol surface; this form adds the
;;; server it is driven through: an ACP server, resident for the life of the deployment.

(define-module (eutopia profile acp)
  #:export (profile))

(define profile
  '((bundle eutopia)
    (serve acp)))
