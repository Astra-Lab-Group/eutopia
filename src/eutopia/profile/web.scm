;;; (eutopia profile web) - a deployment an interface drives.
;;;
;;; The core bundle carries the harness and the protocol surface; this form adds the server
;;; the interface talks to: the interface server, resident for the life of the deployment.

(define-module (eutopia profile web)
  #:export (profile))

(define profile
  '((bundle eutopia)
    (serve web)))
