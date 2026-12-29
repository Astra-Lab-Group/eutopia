;;; (eutopia profile headless) - one task over the command line, no server.
;;;
;;; The core bundle and nothing resident: a one-shot deployment whose entry is `boot`.

(define-module (eutopia profile headless)
  #:export (profile))

(define profile
  '((bundle eutopia)))
