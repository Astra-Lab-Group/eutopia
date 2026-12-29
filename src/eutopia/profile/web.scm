;;; (eutopia profile web) - a deployment an interface drives.
;;;
;;; The core bundle carries the harness and the protocol surfaces; this form says the
;;; deployment is driven by a GUI: it serves the direct wire (protocol-direct) on its
;;; standard streams, and the interface server - a separate process, the GUI's adapter -
;;; spawns the harness and speaks that wire (interface.md §The process model).
;;;
;;; The interface server is not a row here: it is not a component of the harness.

(define-module (eutopia profile web)
  #:export (profile))

(define profile
  '((bundle eutopia)
    (serve web)))
