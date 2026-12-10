;;; eutopia-session — the record, and appending to it.
;;;
;;; Written from docs/reference/session.md. A session stores what happened, not current
;;; state; the state is projected from the record. An entry is never modified once written.

(define-module (eutopia session)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-9)
  #:use-module (ice-9 format)
  #:use-module (eutopia cordis)
  ;; The component contract: what this module provides, its version, the effect body the
  ;; kernel calls, and the service a consumer reads from the context.
  #:export (component-provides component-version
            session-effect-body session-service service-ref
            ;; The record is a value: its constructors and accessors are the types the
            ;; service's operations pass through, not a call path to the component.
            session-open session-append session-entries
            record? entry? is-entry?
            session-entry
            entry-id-of entry-time-of entry-kind-of entry-content-of entry-producer-of
            record-id-of record-entries-of
            ;; the keyword forms the contract is written in
            id producer entry kind content))

(define-syntax id
  (syntax-rules () ((_ value) (list 'id value))))
(define-syntax producer
  (syntax-rules () ((_ value) (list 'producer value))))
(define-syntax entry
  (syntax-rules () ((_ rest ...) (list 'entry rest ...))))
(define-syntax kind
  (syntax-rules () ((_ value) (list 'kind value))))
(define-syntax content
  (syntax-rules () ((_ value) (list 'content value))))

(define (field fields key)
  (let ((p (assq key fields)))
    (and p (cadr p))))

;; ---------------------------------------------------------------------------
;; An entry
;; ---------------------------------------------------------------------------

;; session.md §Record entries: "Each entry carries an identifier, a time, a kind and its
;; content." The producer is kept too: a summary has one, and so does a model reply.
(define-record-type <entry>
  (make-entry id time kind content producer)
  entry?
  (id      entry-id)
  (time    entry-time)
  (kind    entry-kind)
  (content entry-content)
  (producer entry-producer))

;; srfi-9 generates accessors as syntax-transformer bindings, so they cannot be held as
;; values. These procedures are the same operations, callable when a caller has only a
;; reference.
(define (is-entry? value) (entry? value))
(define (entry-id-of e) (entry-id e))
(define (entry-time-of e) (entry-time e))
(define (entry-kind-of e) (entry-kind e))
(define (entry-content-of e) (entry-content e))
(define (entry-producer-of e) (entry-producer e))

(define (session-entry . fields)
  "Build an entry. The identifier and the time are assigned here, once."
  (let ((k (field fields 'kind)))
    (when (not k)
      (error "session: an entry must carry a kind"))
    (make-entry (string-append "e"
                               (number->string (current-time))
                               "-"
                               (number->string (random 1000000)))
                (current-time)
                k
                (field fields 'content)
                (or (field fields 'producer) 'system))))

;; ---------------------------------------------------------------------------
;; The record
;; ---------------------------------------------------------------------------

;; session.md: "A session does not store current state, only what happened."
(define-record-type <record>
  (make-record id producer entries)
  record?
  (id       record-id)
  (producer record-producer)
  (entries  record-entries set-record-entries!))

(define (session-open . fields)
  "Open a record. It exists in memory before it is persisted, which is what makes an
   in-flight task recordable."
  (make-record (or (field fields 'id) "unnamed") (or (field fields 'producer) 'system) '()))

;; session.md: "Every interaction appends one record... An entry is never modified once
;; written." There is no operation here that replaces or removes one.
(define (record-id-of r) (record-id r))
(define (record-entries-of r) (record-entries r))

(define (session-append record e)
  "Append ENTRY to RECORD; return the entry. The record keeps every entry, in order."
  (set-record-entries! record (append (record-entries record) (list e)))
  e)

(define (session-entries record . opts)
  "The record's entries, in time order. With `since`, those written after that entry."
  (let* ((since (let ((p (assq 'since opts))) (and p (cadr p))))
         (all (record-entries record)))
    (cond ((not since) all)
          (else (let loop ((es all) (seen? #f) (out '()))
                  (cond ((null? es) (reverse out))
                        ((string=? (entry-id (car es)) since)
                         (loop (cdr es) #t out))
                        (seen? (loop (cdr es) #t (cons (car es) out)))
                        (else (loop (cdr es) #f out))))))))


;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-session))
(define (component-version) "0.1.0")

(define (service-ref service key)
  "The operation KEY of SERVICE. Asking for one the service does not carry is an error
   at the call site rather than a #f discovered later."
  (let ((p (assq key (cdr service))))
    (if p (cdr p) (error "session: the service has no" key))))

(define (session-service)
  "What a consumer of this component may call. A record is a value the caller holds; the
   record has no instance state, so the effect body provides the operations and nothing
   else."
  (list 'service
        (cons 'open session-open)
        (cons 'append session-append)
        (cons 'entries session-entries)
        (cons 'entry session-entry)
        (cons 'record-id record-id-of)
        (cons 'record-entries record-entries-of)))

(define (session-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (ctx-provide ctx 'eutopia-session (session-service)))
