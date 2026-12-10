;;; eutopia-session-query — many sessions, not the live one.
;;;
;;; Written from docs/reference/session.md §Two kinds of question and §The index is a derived
;;; view.
;;;
;;; Three operations: build an index, score a query vector, drop the index. Scoring works
;;; without an index — direct comparison over the entries — and the index is a cache in front
;;; of it, not a second source of truth.
;;;
;;; An index backend links a C library rather than starting a service. This module holds the
;;; direct-comparison path, which is the right answer below a few thousand entries, and the
;;; seam where an approximate backend goes.

(define-module (eutopia session-query)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:export (
            component-provides component-version
            session-query-effect-body session-query-service service-ref
            query-index-build query-index-drop query-index-built?
            query-score
            query-structural
            ;; keyword forms
            entries model query-vector limit where since kind content-matches
            session entry across path))

(define-syntax entries
  (syntax-rules () ((_ value) (list 'entries value))))
(define-syntax model
  (syntax-rules () ((_ value) (list 'model value))))
(define-syntax query-vector
  (syntax-rules () ((_ value) (list 'query-vector value))))
(define-syntax limit
  (syntax-rules () ((_ value) (list 'limit value))))
(define-syntax where
  (syntax-rules ()
    ;; Clauses are written bare: (where (kind tool-call) (since 10)). The form produces them
    ;; as data: a `kind` in a clause names a filter, not a variable.
    ((_ clause ...) (list 'where '(clause ...)))))
(define-syntax since
  (syntax-rules () ((_ value) (list 'since value))))
(define-syntax kind
  (syntax-rules () ((_ value) (list 'kind value))))
(define-syntax content-matches
  (syntax-rules () ((_ value) (list 'content-matches value))))
(define-syntax session
  (syntax-rules () ((_ value) (list 'session value))))
(define-syntax entry
  (syntax-rules () ((_ value) (list 'entry value))))
(define-syntax across
  (syntax-rules () ((_ value) (list 'across value))))
(define-syntax path
  (syntax-rules () ((_ value) (list 'path value))))

(define (field fields key)
  (let ((p (assq key fields)))
    (and p (cadr p))))

;; ---------------------------------------------------------------------------
;; The index
;; ---------------------------------------------------------------------------

;; (model . entries) while built, #f after a drop. An index names its model because vectors
;; from two models are not comparable.
(define *index* #f)

(define (query-index-build . fields)
  "Build the index from ENTRIES, each a (id . vector) pair, for the named MODEL."
  (let ((es (field fields 'entries))
        (m (field fields 'model)))
    (when (not m)
      (error "session-query: an index names the model that produced its vectors"))
    (set! *index* (cons m es))
    (length es)))

(define (query-index-drop)
  "Discard the index. Scoring continues; it compares directly."
  (set! *index* #f)
  #t)

(define (query-index-built?)
  (if *index* #t #f))

;; ---------------------------------------------------------------------------
;; Scoring
;; ---------------------------------------------------------------------------

(define (dot a b)
  (let ((n (min (vector-length a) (vector-length b))))
    (let loop ((i 0) (acc 0.0))
      (if (< i n)
          (loop (+ i 1) (+ acc (* (vector-ref a i) (vector-ref b i))))
          acc))))

(define (score-entries q entries k)
  "Score every entry against Q and keep the K best. Ordering is by score, then by id, so two
   runs on the same entries answer the same way."
  (let* ((scored (map (lambda (e) (cons (car e) (dot q (cdr e)))) entries))
         (by-score (sort scored (lambda (a b)
                                  (if (= (cdr a) (cdr b))
                                      (string< (car a) (car b))
                                      (> (cdr a) (cdr b)))))))
    (map (lambda (p) (list (string-append "" (car p)) (cdr p)))
         (if k (take by-score (min k (length by-score))) by-score))))

(define (query-score . fields)
  "Score a query VECTOR against the indexed entries, or against the entries given directly.
   The answer does not depend on whether an index exists."
  (let* ((q (field fields 'query-vector))
         (k (field fields 'limit))
         (direct (field fields 'entries))
         (es (cond (direct direct)
                   ((and *index* (null? (cdr *index*))) '())
                   (*index* (cdr *index*))
                   (else '())))
         (m (and *index* (car *index*)))
         (named (field fields 'model)))
    (when (and m named (not (equal? m named)))
      (error "session-query: the index was built for model " m ", not " named))
    (when (and q (vector? q))
      (score-entries q es k))))

;; ---------------------------------------------------------------------------
;; Structural queries
;; ---------------------------------------------------------------------------

(define (clause-value clauses key)
  (let ((p (assq key clauses)))
    (and p (cadr p))))

(define (query-structural . fields)
  "Answer a structural query by reading entries. Each entry is an alist with at least `id`,
   `session`, `kind`, `time` and `content`."
  (let* ((es (field fields 'entries))
         (clauses (field fields 'where))
         (since* (and clauses (clause-value clauses 'since)))
         (kind* (and clauses (clause-value clauses 'kind)))
         (text (and clauses (clause-value clauses 'content-matches)))
         (matching (filter
                    (lambda (e)
                      (and (or (not since*) (>= (cdr (assq 'time e)) since*))
                           (or (not kind*) (eq? (cdr (assq 'kind e)) kind*))
                           (or (not text)
                               (let ((c (cdr (assq 'content e))))
                                 (and (string? c)
                                      (string-contains c text))))))
                    es)))
    (map (lambda (e) (list (cdr (assq 'session e)) (cdr (assq 'id e)))) matching)))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-session-query))
(define (component-version) "0.1.0")

(define (service-ref service key)
  "The operation KEY of SERVICE; one it does not carry is an error at the call site."
  (let ((p (assq key (cdr service))))
    (if p (cdr p) (error "eutopia-session-query: the service has no" key))))

(define (session-query-service)
  "What a consumer of this component may call."
  (list 'service
        (cons 'index-build query-index-build)
        (cons 'index-drop query-index-drop)
        (cons 'index-built? query-index-built?)
        (cons 'score query-score)
        (cons 'structural query-structural)))

(define (session-query-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (ctx-provide ctx 'eutopia-session-query (session-query-service)))

