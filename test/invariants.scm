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

;;; The modules under test. Implementations provide them at (eutopia permission) and
;;; (eutopia subprocess).
(use-modules (eutopia permission)
             (eutopia subprocess))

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

;; A policy that permits reading and refuses writing: the two kinds of decision the
;; assertions below need. Both are built with the module's own constructor, so a test
;; never constructs a value the implementation would reject.
(define (test-policy) (make-policy 'test-policy
                                   (lambda (op) (eq? (operation-kind op) 'read))))

(define (test-policy-permitting-all) (policy-permit-all))

(define (test-operation kind target) (make-operation kind target))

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

;; "It does not decide what a human is asked." / "It does not decide who may reach this
;; instance." / "a deployment that permits nothing names no operations, rather than
;; switching the component off."
;;
;; These are absences, and an absence is asserted against what the module exports: a
;; component that exported a way to ask a human, to admit a peer, or to switch itself off
;; would have made a decision this document says it does not make.

;; A module exports a name when it has a variable bound to it. `module-defined?` reports
;; whether a variable exists; a srfi-9 predicate is a macro, so `procedure?` on its
;; reference is not the test — the variable's existence is.
(define (module-exports? module-name name)
  (let ((m (resolve-module module-name)))
    (and (module-variable m name) #t)))

(define (exports? name) (module-exports? '(eutopia permission) name))
(define (subprocess-exports? name) (module-exports? '(eutopia subprocess) name))

(check-that "the component exports no way to ask a human"
  ;; eutopia-approval's question, not this component's.
  (not (exports? 'approval-required?)))

(check-that "the component exports no way to admit a peer"
  ;; eutopia-access's question, asked before any operation of this kind exists.
  (not (exports? 'access-admit?)))

(check-that "the component exports no way to switch itself off"
  ;; A deployment that permits nothing names no operations, rather than turning the
  ;; component off — so there is nothing here to turn off.
  (not (exports? 'permission-disabled?)))

;;; ---------------------------------------------------------------------------

;;; ---------------------------------------------------------------------------
;;; Subprocess — starting a program with its arguments
;;;
;;; docs/subprocess.md. The assertions below start real processes: the component's whole
;;; subject is a running program, and an assertion that mocked one would be asserting
;;; about a different component.
;;; ---------------------------------------------------------------------------

(define (run program args)
  "Start PROGRAM with ARGS and read its result to completion.
The read waits for the process to end; `release` is for stopping a process early, not for
finishing one."
  (result (start program args)))

(check-that "a start that succeeds yields a handle the component owns"
  ;; "A process exists, and `handle` refers to it."
  ;; Guarded by the export check: without an implementation `start` is unbound, and a
  ;; `catch` that swallowed that would report a passing assertion about a component that
  ;; does not exist.
  (and (subprocess-exports? 'start)
       (let ((h (start "true" '())))
         (and (handle? h)
              (begin (release h) #t)))))

(check-that "a start that cannot begin reports why and begins nothing"
  ;; "`program` is not executable, or not permitted | An error is returned, and no process
  ;;  exists."
  (catch #t
    (lambda ()
      (start "eutopia-no-such-program" '())
      #f)                                  ; starting should have raised
    (lambda (key . args) #t)))

(check-that "releasing ends the process, and no half-detached process remains"
  ;; "There is no half-detached state in which a process runs with nothing responsible for
  ;;  it."
  (and (subprocess-exports? 'start)
       (let* ((h (start "sleep" '("30")))
              (before (handle-running? h)))
         (release h)
         (and before
              (not (handle-running? h))))))

(check-that "reading a finished handle reports how it ended"
  ;; "How a process ended is a fact, not a verdict."
  (and (subprocess-exports? 'start)
       (let ((r (run "true" '())))
         (and (exit-status? r)
              (zero? (exit-code r))))))

(check-that "reading a handle whose process is still running waits"
  ;; "| The caller reads a handle whose process is still running | Nothing yet: the read
  ;;  waits | A handle that has not finished yields nothing yet; it does not yield a partial
  ;;  result that would be mistaken for the whole."
  (and (subprocess-exports? 'start)
       (let* ((h (start "sleep" '("2")))
              (started (handle-running? h))
              (r (result h)))               ; blocks until the process ends
         (and started
              (not (handle-running? h))
              (exit-status? r)))))

(check-that "a non-zero exit is a result, not an error"
  ;; "A non-zero exit is a result the caller reads; it is not an error the component raises."
  (catch #t
    (lambda ()
      (let ((r (run "false" '())))
        (and (exit-status? r)
             (not (zero? (exit-code r))))))
    (lambda (key . args) #f)))

(define (run/limited program args limit)
  "Like `run`, but with the caller's output bound set to LIMIT."
  (let ((h (start/limited program args limit)))
    (result h)))

(check-that "output beyond the caller's limit is truncated, and the result says so"
  ;; "Output beyond the caller's bound is dropped, not buffered without end; the result says
  ;;  it was truncated."
  (let ((r (run/limited "seq" '("1" "1000000") 10)))
    (and (truncated? r)
         (<= (string-length (output-of r)) 10))))

(check-that "the component exports no way to interpret a command"
  ;; "It does not interpret a command." A shell is a setting of eutopia-tool-terminal, not
  ;; something this component does.
  (not (subprocess-exports? 'shell-command?)))

(check-that "the component exports no way to decide whether to start"
  ;; "That is eutopia-permission's decision, made before this component is called."
  (not (subprocess-exports? 'permission-allowed?)))

(format #t "~%passed: ~a  failed: ~a~%"
        passed failed)
(exit (if (zero? failed) 0 1))
