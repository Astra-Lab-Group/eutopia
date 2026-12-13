;;; (eutopia bundle improvement) — what 0.2.0 adds.
;;;
;;; The two components 0.2.0 delivers. `eutopia-rsi` is a library the loop calls, not a row:
;;; it publishes no service and is activated by nobody, so a row for it would name a module
;;; with no effect body. `eutopia-norma` is a row: it contributes principles into the context
;;; the assembler reads.

(define-module (eutopia bundle improvement)
  #:export (bundle-rows))

(define bundle-rows
  '((component (id norma)
               (name eutopia-norma)
               (version "0.1.0"))
    (component (id rsi)
               (name eutopia-rsi)
               (version "0.2.0"))))
