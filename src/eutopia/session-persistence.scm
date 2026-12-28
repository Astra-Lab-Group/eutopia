;;; eutopia-session-persistence — a record survives a process, and nothing about meaning.
;;;
;;; Written from docs/reference/session.md §Storage, §Privacy and §Recovery. A record is one
;;; S-expression document per task. Recovery discards an incomplete last entry rather than
;;; failing the session.

(define-module (eutopia session-persistence)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (eutopia session)
  #:use-module (ice-9 format)
  #:export (
            component-provides component-version
            session-persistence-effect-body session-persistence-service
            session-store session-load session-append-to-store
            path task))

(define-syntax path
  (syntax-rules () ((_ value) (list 'path value))))
(define-syntax task
  (syntax-rules () ((_ value) (list 'task value))))
;; The entry keyword forms its document uses; `id` and `time` travel with a stored entry so
;; it reads back as itself.
(define-syntax id
  (syntax-rules () ((_ value) (list 'id value))))
(define-syntax time
  (syntax-rules () ((_ value) (list 'time value))))
(define-syntax kind
  (syntax-rules () ((_ value) (list 'kind value))))
(define-syntax content
  (syntax-rules () ((_ value) (list 'content value))))
(define-syntax producer
  (syntax-rules () ((_ value) (list 'producer value))))

(define (field fields key)
  (let ((p (assq key fields)))
    (and p (cadr p))))

;; ---------------------------------------------------------------------------
;; The document
;; ---------------------------------------------------------------------------

(define (record->document record)
  (list 'record
        (list 'schema 1)
        (list 'task (record-id-of record))
        (cons 'entries (map entry->sexp (record-entries-of record)))))

(define (entry->sexp e)
  (list 'entry
        (list 'id (entry-id-of e))
        (list 'time (entry-time-of e))
        (list 'kind (entry-kind-of e))
        (list 'producer (entry-producer-of e))
        (list 'content (entry-content-of e))))

(define (sexp->entry s)
  "One stored entry, read back as the same entry: its own identifier and time travel with it,
   which is what lets a later `since` cursor or a fork's `at` name it."
  (let ((get (lambda (k) (let ((p (assq k (cdr s)))) (and p (cadr p))))))
    (cond ((assq 'id (cdr s))
           (session-entry (id (get 'id))
                          (time (get 'time))
                          (kind (get 'kind))
                          (content (get 'content))
                          (producer (get 'producer))))
          (else
           (session-entry (kind (get 'kind))
                          (content (get 'content))
                          (producer (get 'producer)))))))

;; ---------------------------------------------------------------------------
;; Writing
;; ---------------------------------------------------------------------------

(define (write-document document p)
  "Write DOCUMENT through a temporary file and a rename: a reader sees the old record or the
   new one, never a partial one."
  (let ((tmp (string-append p ".tmp")))
    (let ((port (open-file tmp "w")))
      (write document port)
      (newline port)
      (force-output port)
      (close-port port))
    (rename-file tmp p)
    p))

(define (session-store record . fields)
  "Write RECORD as one document."
  (let ((p (field fields 'path)))
    (when (not p) (error "session-persistence: a store needs a path"))
    (write-document (record->document record) p)))

(define (session-append-to-store . fields)
  "Append one entry to the record at PATH."
  (let* ((p (field fields 'path))
         (e (field fields 'entry))
         (record (if (file-exists? p)
                     (session-load (path p))
                     (session-open (id (field fields 'task)) (producer 'system)))))
    (session-append record e)
    (session-store record (path p))))

;; ---------------------------------------------------------------------------
;; Reading
;; ---------------------------------------------------------------------------

(define (session-load . fields)
  "Read a record back. An unreadable record is an error: no empty session is invented for it."
  (let ((p (field fields 'path)))
    (cond
     ((not (file-exists? p))
      (error "session-persistence: no record at " p))
     (else
      (let* ((port (open-file p "r"))
             (doc (catch #t (lambda () (read port)) (lambda (key . args) 'unreadable))))
        (close-port port)
        (cond
         ((eq? doc 'unreadable)
          (error "session-persistence: the record at " p " is not readable"))
         ((not (and (pair? doc) (eq? (car doc) 'record)))
          (error "session-persistence: the document at " p " is not a record"))
         (else
          (let* ((task-field (assq 'task (cdr doc)))
                 (task-id (and task-field (cadr task-field)))
                 (entries-field (assq 'entries (cdr doc)))
                 (entries (if entries-field (cdr entries-field) '()))
                 (record (session-open (id task-id) (producer 'system))))
            ;; A malformed entry is skipped and the rest are kept: an incomplete tail is the
            ;; one case the contract names, and dropping it must not lose the record.
            (for-each (lambda (s)
                        (if (and (pair? s) (eq? (car s) 'entry))
                            (session-append record (sexp->entry s))
                            #t))
                      entries)
            record))))))))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-session-persistence))
(define (component-version) "0.1.1")

(define (session-persistence-service)
  "What a consumer of this component may call."
  (list 'service
        (cons 'store session-store)
        (cons 'load session-load)
        (cons 'append session-append-to-store)))

(define (session-persistence-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (ctx-provide ctx 'eutopia-session-persistence (session-persistence-service)))

