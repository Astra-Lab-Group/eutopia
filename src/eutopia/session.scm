;;; eutopia-session — the record, and appending to it.
;;;
;;; Written from docs/reference/session.md. A session stores what happened, not current
;;; state; the state is projected from the record. An entry is never modified once written.

(define-module (eutopia session)
  #:use-module (eutopia service)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-9)
  #:use-module (srfi srfi-13)
  #:use-module (ice-9 format)
  #:use-module (eutopia cordis)
  ;; The component contract: what this module provides, its version, the effect body the
  ;; kernel calls, and the service a consumer reads from the context.
  #:export (component-provides component-version
            session-effect-body session-service
            ;; The record is a value: its constructors and accessors are the types the
            ;; service's operations pass through, not a call path to the component.
            session-open session-append session-entries
            ;; The observer every append passes through: a caller that needs to see every
            ;; entry — a stream, an audit — binds it rather than relying on one write path
            ;; (session.md §Record entries: a tool that writes a snapshot is not the loop).
            current-append-observer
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

;; session.md §Entries a component owns: `plugin:` names a namespace of kinds, each written by
;; the component that owns the state. The namespace is closed — a name that does not follow the
;; grammar is refused at write time, rather than accepted as a kind the projection would then
;; have to guess at. Each segment starts with a lowercase letter or a digit and holds lowercase
;; letters, digits, `.`, `_` and `-`.
(define (lowercase? c)
  (and (char-alphabetic? c) (char<? c #\a)))

(define (segment-start? c)
  (or (char-numeric? c) (char-alphabetic? c)))

(define (segment-char? c)
  (or (segment-start? c)
      (and (char-alphabetic? c) (not (lowercase? c)))
      (memv c '(#\. #\_ #\-))))

(define (well-formed-plugin-kind? k)
  (let ((text (if (symbol? k) (symbol->string k) k)))
    (and (string? text)
         (string-prefix? "plugin:" text)
         (let loop ((rest (string-drop text 7)) (first? #t) (seen? #f))
           (cond ((string-null? rest) (and (not first?) seen?))
                 ((char=? (string-ref rest 0) #\/)
                  ;; a separator closes a segment: one must have been seen, or the name holds
                  ;; an empty segment (`plugin:/jobs`), which the grammar does not admit.
                  (and seen? (loop (string-drop rest 1) #t #f)))
                 (first? (and (not (lowercase? (string-ref rest 0)))
                              (segment-start? (string-ref rest 0))
                              (loop (string-drop rest 1) #f #t)))
                 (else (and (segment-char? (string-ref rest 0))
                            (loop (string-drop rest 1) #f #t))))))))

(define (session-entry . fields)
  "Build an entry. A caller that supplies an identifier or a time keeps it — that is how a
   stored entry is read back as itself, the same id a `since` cursor and a fork's `at`
   name. Without them the entry gets a fresh id and the present time."
  (let ((k (field fields 'kind)))
    (when (not k)
      (error "session: an entry must carry a kind"))
    (when (and (symbol? k)
               (string-prefix? "plugin:" (symbol->string k))
               (not (well-formed-plugin-kind? k)))
      (error "session: a plugin entry's name is plugin: followed by lowercase segments" k))
    (make-entry (or (field fields 'id)
                    (string-append "e"
                                   (number->string (current-time))
                                   "-"
                                   (number->string (random 1000000))))
                (or (field fields 'time) (current-time))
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

(define current-append-observer (make-parameter #f))

(define (session-append record e)
  "Append ENTRY to RECORD; return the entry. The record keeps every entry, in order.

   The observer bound by `current-append-observer` sees every entry written, whoever wrote
   it: the loop's own entries and a tool's snapshot alike. A tool that records something
   (a todo list, a question) appends to the record directly, so an observer attached only to
   the loop's own append path would never see it — and a surface that reads the record would
   show a list the stream never mentioned."
  (set-record-entries! record (append (record-entries record) (list e)))
  (when (current-append-observer) ((current-append-observer) e))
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
