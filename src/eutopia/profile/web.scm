;;; (eutopia profile web) - a deployment an interface drives.
;;;
;;; The core bundle carries the harness and the protocol surface; this form adds the server
;;; the interface talks to: the interface server (a row of its own - it is a shell, not a
;;; core component), and the `(serve web)` that starts it.

(define-module (eutopia profile web)
  #:export (profile))

(define profile
  '((bundle eutopia)
    (component (id ui-server)
               (name eutopia-ui-server)
               (version "0.3.0")
               (inject protocol-host))
    (serve web)))
