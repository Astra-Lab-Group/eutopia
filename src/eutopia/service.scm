;;; eutopia-service — a service and its reader.
;;;
;;; Written from docs/reference/assembly.md §What a component is: a component publishes a key
;;; bound to a service, and a consumer asks the service for an operation by name. The reader
;;; is one procedure, stated once, because every consumer needs it and a copy per component
;;; would let two of them disagree.

(define-module (eutopia service)
  #:export (service service-ref))

(define (service . operations)
  "A keyed set of procedures, as a component publishes it."
  (cons 'service operations))

(define (service-ref service key)
  "The operation KEY of SERVICE. An operation the service does not carry is an error at the
   call site rather than a #f the caller discovers later."
  (let ((p (assq key (cdr service))))
    (if p (cdr p) (error "service has no operation" key))))
