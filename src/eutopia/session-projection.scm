;;; eutopia-session-projection — a pure fold from the record to the messages.
;;;
;;; Written from docs/reference/session.md. Projection stores nothing; it keeps a watermark at
;;; most, and the same record with the same options yields the same messages.

(define-module (eutopia session-projection)
  #:use-module (eutopia service)
  #:use-module (srfi srfi-1)
  #:use-module (eutopia cordis)
  #:use-module (eutopia session)
  #:use-module (ice-9 format)
  #:export (component-provides component-version
            session-projection-effect-body session-projection-service
            session-project))

(define-syntax window
  (syntax-rules () ((_ value) (list 'window value))))
(define-syntax task
  (syntax-rules () ((_ value) (list 'task value))))

(define (field fields key)
  (let ((p (assq key fields)))
    (and p (cadr p))))

;; session.md §The record and the surface: "A surface is projected from the record, and every
;; surface entry names the record entry it came from. An entry written by the model is on the
;; surface; an entry written for the record alone — a bookkeeping marker — is not."
(define (on-surface? e)
  ;; `input` is a message a writer put into the conversation (steer, inject): it is a user
  ;; message the model reads, not a bookkeeping marker (input-modes.md).
  ;; A `tool-call` entry is not a message of its own: the reply that requested it carries
  ;; the calls (`calls`), and a projected message for the entry would send each call twice.
  (memq (entry-kind-of e) '(task reply tool-result summary conclusion input)))

;; session.md §Projection: what the model is sent. A tool call belongs to the assistant turn
;; that made it, and only its result is a message of its own; a provider that received a
;; tool call as a `tool` message would have no assistant turn to attach it to. The reply
;; carries the calls, so the reply is that assistant message.
(define (entry->message e)
  (list (cons 'role (case (entry-kind-of e)
                      ((task input) 'user)
                      ((reply conclusion summary) 'assistant)
                      ((tool-result) 'tool)
                      (else 'system)))
        (cons 'content (entry-content-of e))
        (cons 'from (entry-id-of e))))

;; session.md §Projection: "The projection applies each `compact` entry in the order the
;; entries were written. A compact entry's positions refer to the surface as it stood when
;; the entry was written, so a later compaction sees what an earlier one left."
;;
;; So this is a fold over the record, not a single pass over the final surface: each
;; `compact` entry is applied to the surface as it is at that point in the record.

(define (range-of entry)
  "ENTRY's `(start . end)` when it is a `compact` entry, and #f otherwise."
  (and (eq? (entry-kind-of entry) 'compact)
       (let* ((c (entry-content-of entry))
              (r (and (pair? c) (assq-ref c 'shadowed))))
         (and (pair? r)
              (number? (car r))
              (number? (cdr r))
              (<= (car r) (cdr r))
              r))))

(define (positions-in range)
  "The surface positions RANGE names, inclusive."
  (iota (+ 1 (- (cdr range) (car range))) (car range)))

(define (session-project record . opts)
  "Fold RECORD into the messages a model is sent. Pure: the same record and the same options
   yield the same messages."
  (let* ((entries (session-entries record))
         (surface (filter on-surface? entries)))
    ;; session.md §Projection: each `compact` entry is applied in the order the entries were
    ;; written, to the surface as it stands at that point. So this walks the record once and
    ;; rewrites `surf` at every compaction; the result is the surface after all of them.
    (let walk ((rest entries) (surf surface) (pending-summary #f))
      (if (null? rest)
          (map entry->message surf)
          (let ((range (range-of (car rest))))
            (if (not range)
                (walk (cdr rest) surf
                      ;; The summary is remembered from the record, not from `surf`: by the
                      ;; time the `compact` entry that names it is reached, the rewrite has
                      ;; already moved it to the range's first position.
                      (if (eq? (entry-kind-of (car rest)) 'summary)
                          (car rest)
                          pending-summary))
                (let* ((positions (positions-in range))
                       ;; The summary is shown at the range's first position. That is the
                       ;; first of the positions the range names, so it is read from them
                       ;; rather than from the range a second time.
                       (first-position (if (null? positions) #f (car positions)))
                       ;; The summary is written after the range, so it holds a position of
                       ;; its own; it is shown at the range's first position instead.
                       (summary-at (and pending-summary
                                        (let index ((xs surf) (n 1))
                                          (cond ((null? xs) #f)
                                                ((eq? (car xs) pending-summary) n)
                                                (else (index (cdr xs) (+ n 1))))))))
                  (walk
                   (cdr rest)
                   (let replace ((xs surf) (n 1) (out '()))
                     (cond
                      ((null? xs) (reverse out))
                      ((and pending-summary first-position (= n first-position))
                       ;; The range's first position shows the summary. This test comes
                       ;; before the drop test: `start` is itself one of the positions the
                       ;; range names, so checking the range first would skip it and the
                       ;; summary would never appear.
                       (replace (cdr xs) (+ n 1) (cons pending-summary out)))
                      ((or (memv n positions)
                           (and summary-at (= n summary-at)))
                       ;; The rest of the range, and the summary's own position.
                       (replace (cdr xs) (+ n 1) out))
                      (else
                       (replace (cdr xs) (+ n 1) (cons (car xs) out)))))
                   #f))))))))


;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-session-projection))
(define (component-version) "0.2.0")

(define (session-projection-service)
  "What a consumer of this component may call. Projection is a pure fold, so the service is
   the fold and nothing else: there is no state to hold."
  (list 'service (cons 'project session-project)))

(define (session-projection-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (ctx-provide ctx 'eutopia-session-projection (session-projection-service)))
