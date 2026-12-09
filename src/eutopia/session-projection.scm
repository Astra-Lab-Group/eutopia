;;; eutopia-session-projection — a pure fold from the record to the messages.
;;;
;;; Written from docs/reference/session.md. Projection stores nothing; it keeps a watermark at
;;; most, and the same record with the same options yields the same messages.

(define-module (eutopia session-projection)
  #:use-module (srfi srfi-1)
  #:use-module (eutopia session)
  #:use-module (ice-9 format)
  #:export (session-project))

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
  (memq (entry-kind-of e) '(task reply tool-call tool-result summary conclusion)))

(define (entry->message e)
  (list (cons 'role (case (entry-kind-of e)
                      ((task) 'user)
                      ((reply conclusion summary) 'assistant)
                      ((tool-call tool-result) 'tool)
                      (else 'system)))
        (cons 'content (entry-content-of e))
        (cons 'from (entry-id-of e))))

;; session.md: "Compaction changes the surface, not the record." A `compact` entry names a
;; range it covers; the surface skips those entries and shows the summary instead.
(define (covered-ids entries)
  (append-map (lambda (e)
                (if (eq? (entry-kind-of e) 'compact)
                    (let ((c (entry-content-of e)))
                      (or (assq-ref c 'covers) '()))
                    '()))
              entries))

(define (session-project record . opts)
  "Fold RECORD into the messages a model is sent. Pure: the same record and the same options
   yield the same messages."
  (let* ((entries (session-entries record))
         (covered (covered-ids entries))
         (visible (filter (lambda (e) (and (on-surface? e)
                                           (not (member (entry-id-of e) covered))))
                          entries)))
    (map entry->message visible)))
