;;; eutopia-agent-loop — the loop itself.
;;;
;;; Written from docs/reference/agent.md §The loop.
;;;
;;; The loop stops when the model requests no further tool, or when the task is cancelled.
;;; There is no step budget, no goal detector, and no notion of "almost done".

(define-module (eutopia agent-loop)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (eutopia agent)
  #:export (agent-loop-start agent-loop-step agent-loop-stop agent-loop-register-factory
            ;; keyword forms
            agent task reason))

(define-syntax agent
  (syntax-rules () ((_ value) (list 'agent value))))
(define-syntax task
  (syntax-rules () ((_ value) (list 'task value))))
(define-syntax reason
  (syntax-rules () ((_ value) (list 'reason value))))

(define (field fields key)
  (let ((p (assq key fields)))
    (and p (cadr p))))

(define (agent-value entry key)
  (let ((p (assq key (cdr entry))))
    (and p (cadr p))))

;; ---------------------------------------------------------------------------
;; The factory
;; ---------------------------------------------------------------------------

;; "The loop registers that factory." Building is all the registry is given: it does not know
;; how to run an agent, and this is where an agent comes from.
(define (built-agent sess cfg)
  (let* ((identity (and (pair? cfg) (let ((p (assq 'id cfg))) (and p (cadr p)))))
         (role-value (and (pair? cfg) (let ((p (assq 'role cfg))) (and p (cadr p))))))
    (list 'agent
          (list 'id identity)
          (list 'session sess)
          (list 'role role-value))))

(define (agent-loop-register-factory)
  (agent-register-factory built-agent))

;; ---------------------------------------------------------------------------
;; Running
;; ---------------------------------------------------------------------------

(define *runs* '())   ; (id . state), state = (running | stopped), newest first

(define (run-state id)
  (let ((p (assq id *runs*))) (and p (cdr p))))

(define (set-run-state! id value)
  (set! *runs* (cons (cons id value) (remove (lambda (p) (equal? (car p) id)) *runs*))))

(define (agent-loop-start agent-entry . fields)
  "Start driving AGENT_ENTRY on TASK. The loop does not decide when to stop."
  (let ((identity (agent-value agent-entry 'id))
        (t (field fields 'task)))
    (when (not identity) (error "agent-loop: an agent has an id"))
    (when (not t) (error "agent-loop: a start needs a task"))
    (set-run-state! identity 'running)
    (list 'started identity t)))

(define (agent-loop-step agent-entry)
  "One step. A step reports either that the loop continues or that it is done, and a done step
   carries the conclusion. It reports one of those two, never both and never neither."
  (let* ((identity (agent-value agent-entry 'id))
         (state (run-state identity)))
    (cond
     ((not state) (error "agent-loop: the agent was not started"))
     ((eq? state 'stopped) (list 'done 'cancelled))
     (else (list 'continue)))))

(define (agent-loop-stop agent-entry . fields)
  "Stop. A cancelled run reports done with the reason it was cancelled, which is not a failure."
  (let ((identity (agent-value agent-entry 'id))
        (why (field fields 'reason)))
    (set-run-state! identity 'stopped)
    (list 'done (or why 'cancelled))))
