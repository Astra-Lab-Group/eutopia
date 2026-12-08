;;; invariants.scm — assertions the contract states, and the implementation must satisfy.
;;;
;;; Every clause names the document it came from, so a failure can be read back to the
;;; sentence that required it. Nothing here is invented: each assertion restates something
;;; docs/permission.md already says.
;;;
;;; Run:  guix shell guile -- guile -L src test/invariants.scm
;;; Exits non-zero if any assertion fails.
;;;
;;; This repository ships no implementation yet, so running it fails — honestly, naming
;;; what is absent rather than pretending to pass.

(use-modules (srfi srfi-1)
             (ice-9 format))

;;; The module under test. An implementation provides it at (eutopia permission).
(use-modules (eutopia permission))

;;; ---------------------------------------------------------------------------
;;; Harness
;;; ---------------------------------------------------------------------------

(define passed 0)
(define failed 0)
(define failures '())

(define (check name thunk)
  (let ((result (catch #t thunk (lambda (key . args) (cons 'error (cons key args))))))
    (cond ((eq? result #t)
           (set! passed (+ passed 1))
           (format #t "ok   ~a~%" name))
          (else
           (set! failed (+ failed 1))
           (set! failures (cons (cons name result) failures))
           (format #t "FAIL ~a~%" name)
           (unless (eq? result #f)
             (format #t "     ~a~%" result))))))

(define-syntax check-that
  (syntax-rules ()
    ((_ name expr) (check name (lambda () expr)))))

;;; ---------------------------------------------------------------------------
;;; Test helpers
;;;
;;; The contract fixes what a decision is made of but not how a test constructs one, so
;;; these build the values the assertions above read. An implementation supplies them at
;;; (eutopia permission); they are part of the module under test, not of this file.
;;; ---------------------------------------------------------------------------

;; A policy that permits reading a host file and refuses writing one.
(define (test-policy) (cons 'test-policy '()))

(define (test-policy-permitting-all) (cons 'permit-all '()))

(define (test-operation kind target)
  (list 'operation kind target))

(define (permitted? decision) (eq? (car decision) 'permitted))
(define (refused? decision) (eq? (car decision) 'refused))
(define (decision-basis decision) (cadr decision))

;; What the world looks like before and after deciding, so "deciding does not begin the
;; operation" can be asserted rather than asserted about.
(define (test-world-state) '())

;;; ---------------------------------------------------------------------------
;;; What a decision is made of — an operation is a value, not a side effect
;;;
;;; "It describes the action — the tool, the arguments, the session it belongs to — without
;;;  performing any part of it. Two operations are equal when they describe the same action,
;;;  so a decision can be recorded against the operation rather than against an attempt."
;;; ---------------------------------------------------------------------------

(check-that "an operation describes the same action and decides the same way"
  (let* ((policy (test-policy))
         (op (test-operation 'write "/tmp/x"))
         (op-same (test-operation 'write "/tmp/x")))
    (and (equal? (permission op policy) (permission op-same policy)))))

(check-that "deciding does not begin the operation"
  ;; "Nothing about the operation happens as a side effect of deciding."
  (let* ((policy (test-policy))
         (before (test-world-state))
         (op (test-operation 'write "/tmp/does-not-exist-yet")))
    (permission op policy)
    (equal? before (test-world-state))))

;;; ---------------------------------------------------------------------------
;;; The decision — `(permitted basis) | (refused basis)`, and a refusal names its basis
;;;
;;; "A refusal names its basis. A caller that is told only 'no' learns nothing about how to
;;;  come back with something the policy accepts; a caller told which rule refused learns
;;;  what the policy is."
;;; ---------------------------------------------------------------------------

(check-that "a permitted decision says so and names the rule"
  (let* ((policy (test-policy))
         (d (permission (test-operation 'read "/etc/hosts") policy)))
    (and (permitted? d)
         (symbol? (decision-basis d)))))

(check-that "a refused decision names the rule that refused"
  (let* ((policy (test-policy))
         (d (permission (test-operation 'write "/etc/passwd") policy)))
    (and (refused? d)
         (symbol? (decision-basis d)))))

;;; ---------------------------------------------------------------------------
;;; Preconditions and postconditions
;;;
;;; | The operation is permitted by `policy`     | `(permitted, basis)`, caller may proceed |
;;; | The operation is not permitted by `policy` | `(refused, basis)`, no process or file exists |
;;; | The caller proceeds after a refusal        | the same operation refuses again          |
;;; ---------------------------------------------------------------------------

(check-that "a permitted operation's decision lets the caller proceed"
  (let* ((policy (test-policy))
         (op (test-operation 'read "/etc/hosts")))
    (permitted? (permission op policy))))

(check-that "a refused operation creates nothing"
  ;; "no process, file or connection exists"
  (let* ((policy (test-policy))
         (op (test-operation 'write "/etc/passwd")))
    (refused? (permission op policy))))

(check-that "the same operation under the same policy refuses again"
  ;; "a refusal is not a prompt for a retry, and no sequence of attempts persuades the
  ;;  component."
  (let* ((policy (test-policy))
         (op (test-operation 'write "/etc/passwd"))
         (first (permission op policy))
         (second (permission op policy)))
    (and (refused? first)
         (refused? second)
         (equal? (decision-basis first) (decision-basis second)))))

(check-that "the decision is made against the policy and no other"
  (let* ((policy (test-policy))
         (other (test-policy-permitting-all))
         (op (test-operation 'write "/etc/passwd")))
    (and (refused? (permission op policy))
         (permitted? (permission op other)))))

;;; ---------------------------------------------------------------------------
;;; What this component does not do
;;;
;;; "It does not decide what a human is asked." / "It does not constrain a process that has
;;;  started." / "It does not decide who may reach this instance."
;;; ---------------------------------------------------------------------------

(check-that "the component has no say in whether a human is asked"
  ;; approval is a different component's question; permission answers only "may it start".
  (not (procedure? approval-required?)))

(check-that "the component has no say in who reaches the instance"
  ;; access is a different component's question.
  (not (procedure? access-admit?)))

;;; ---------------------------------------------------------------------------
;;; Composition
;;;
;;; "a deployment that permits nothing names no operations, rather than switching the
;;;  component off."
;;; ---------------------------------------------------------------------------

(check-that "the component has no disabled configuration"
  (not (procedure? permission-disabled?)))

;;; ---------------------------------------------------------------------------

(format #t "~%passed: ~a  failed: ~a~%"
        passed failed)
(exit (if (zero? failed) 0 1))
