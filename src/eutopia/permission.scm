;;; eutopia-permission — whether one operation may start.
;;;
;;; This module implements docs/permission.md. Every function here answers a clause of
;;; that document; a change to one is a change to the contract, and the contract is what
;;; the assertions in test/invariants.scm are written from.
;;;
;;; The decision happens before the start: a refused operation produces no process, no file
;;; and no network connection. An operation is a value, not a side effect — it describes
;;; the action without performing any part of it, so two operations describing the same
;;; action decide the same way.

(define-module (eutopia permission)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-9)
  #:use-module (ice-9 format)
  #:export (permission
            make-operation
            operation?
            operation-kind
            operation-target
            permitted?
            refused?
            decision-basis
            make-policy
            policy?
            policy-permit-all
            policy-permit-none))

;;; ---------------------------------------------------------------------------
;;; An operation
;;; ---------------------------------------------------------------------------

;; An operation describes the action — the tool, the arguments, the session it belongs to
;; — without performing any part of it. Two operations are equal when they describe the
;; same action, so a decision can be recorded against the operation rather than against an
;; attempt (docs/permission.md §What a decision is made of).

(define-record-type <operation>
  (make-operation-raw kind target)
  operation?
  (kind   operation-kind)
  (target operation-target))

(define (make-operation kind target)
  "An operation describing KIND acting on TARGET.
An operation is a value: constructing one begins nothing."
  (unless (symbol? kind)
    (error "make-operation: kind must be a symbol" kind))
  (make-operation-raw kind target))

;;; ---------------------------------------------------------------------------
;;; A policy
;;; ---------------------------------------------------------------------------

;; The policy is a value of configuration: which operations are permitted, and under what
;; conditions, is carried by the composition. This component reads it and applies it; it
;; does not invent a rule, and it cannot be talked out of one.

(define-record-type <policy>
  (make-policy-raw name permit?)
  policy?
  (name    policy-name)
  (permit? policy-permit?))

(define (make-policy name permit?)
  "A policy named NAME that decides with PERMIT? — a predicate over an operation.
PERMIT? returns a truthy value when the operation may start, and its basis is NAME."
  (unless (and (symbol? name) (procedure? permit?))
    (error "make-policy: name must be a symbol and permit? a procedure" name permit?))
  (make-policy-raw name permit?))

(define (policy-permit-all)
  "A policy that permits every operation.
A deployment that trusts its model completely still starts processes; this is that policy."
  (make-policy 'permit-all (lambda (op) #t)))

(define (policy-permit-none)
  "A policy that refuses every operation.
A deployment that permits nothing names no operations, rather than switching the component
off — and this is what naming none looks like."
  (make-policy 'permit-none (lambda (op) #f)))

;;; ---------------------------------------------------------------------------
;;; A decision
;;; ---------------------------------------------------------------------------

;; decision = (permitted basis) | (refused basis). A refusal names its basis: a caller
;; told only "no" learns nothing about how to come back with something the policy
;; accepts; a caller told which rule refused learns what the policy is.

(define (permitted? decision) (eq? (car decision) 'permitted))
(define (refused? decision)   (eq? (car decision) 'refused))
(define (decision-basis decision) (cadr decision))

;;; ---------------------------------------------------------------------------
;;; The decision
;;; ---------------------------------------------------------------------------

(define (permission operation policy)
  "Decide whether OPERATION may start, against POLICY.
Returns (permitted basis) or (refused basis), where basis names the rule that decided.
Nothing about OPERATION happens as a side effect: reading the policy, matching the
operation against it and constructing the decision leave the world as it was
(docs/permission.md §Preconditions and postconditions)."
  (unless (operation? operation)
    (error "permission: not an operation" operation))
  (unless (policy? policy)
    (error "permission: not a policy" policy))
  (let ((basis (policy-name policy))
        (verdict ((policy-permit? policy) operation)))
    (if verdict
        (list 'permitted basis)
        (list 'refused basis))))
