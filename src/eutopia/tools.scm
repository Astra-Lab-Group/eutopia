;;; eutopia-tools — the registry, and the call protocol.
;;;
;;; Written from docs/reference/tools.md. A tool is declared once, is visible only when its
;;; scope admits it, and is called by name with arguments. The visible set and the callable
;;; set are the same set: a prompt must never show a tool the registry would refuse.

(define-module (eutopia tools)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-9)
  #:use-module (ice-9 format)
  #:export (tools-register tools-visible tools-call
            tools-clear
            result-content result-error denied?
            denied-reason failed?
            ;; the keyword forms the contract is written in
            name schema execute arguments step agent))

(define-syntax name
  (syntax-rules () ((_ value) (list 'name value))))
(define-syntax schema
  (syntax-rules () ((_ value) (list 'schema value))))
(define-syntax execute
  (syntax-rules () ((_ value) (list 'execute value))))
(define-syntax arguments
  (syntax-rules () ((_ value) (list 'arguments value))))
(define-syntax step
  (syntax-rules () ((_ value) (list 'step value))))
(define-syntax agent
  (syntax-rules () ((_ value) (list 'agent value))))

(define (field fields key)
  (let ((p (assq key fields)))
    (and p (cadr p))))

;; ---------------------------------------------------------------------------
;; Results
;; ---------------------------------------------------------------------------

;; tools.md: "A refusal and a failure are different results. A model that cannot tell them
;; apart retries the wrong one."
(define-record-type <outcome>
  (make-outcome kind payload)
  outcome?
  (kind    outcome-kind)
  (payload outcome-payload))

(define (result-content value) (make-outcome 'content value))
(define (result-error value)   (make-outcome 'error value))
(define (deny reason)          (make-outcome 'denied reason))

(define (denied? o) (and (outcome? o) (eq? (outcome-kind o) 'denied)))
(define (denied-reason o) (and (denied? o) (outcome-payload o)))
(define (failed? o) (and (outcome? o) (eq? (outcome-kind o) 'error)))

;; ---------------------------------------------------------------------------
;; The registry
;; ---------------------------------------------------------------------------

(define registry '())

(define-record-type <tool>
  (make-tool name schema execute scope)
  tool?
  (name    tool-name)
  (schema  tool-schema)
  (execute tool-execute)
  (scope   tool-scope))

;; tools.md: "Registering a name twice is an error rather than a replacement. A tool exists
;; while its disposer has not been called."
(define (tools-register . fields)
  "Register a tool; return the disposer that removes it."
  (let* ((n (field fields 'name))
         (s (field fields 'schema))
         (e (field fields 'execute))
         (scope (or (field fields 'scope) 'all)))
    (when (not n)
      (error "tools: a tool must have a name"))
    (when (not (procedure? e))
      (error "tools: a tool must have an execute procedure"))
    (when (any (lambda (t) (eq? (tool-name t) n)) registry)
      (error "tools: a tool named " n " is already registered"))
    (let ((tool (make-tool n s e scope)))
      (set! registry (cons tool registry))
      (lambda ()
        (set! registry (remove (lambda (t) (eq? t tool)) registry))
        #t))))

(define (tools-clear)
  "Remove every registration. For tests and for unloading an instance."
  (set! registry '())
  #t)

(define (admitted? tool step-value)
  "Whether STEP admits this tool. tools.md: admission is per step; a tool's own condition
   decides, and the set the prompt shows is the set a call may reach."
  (let ((scope (tool-scope tool)))
    (or (eq? scope 'all)
        (and (list? scope) (memq step-value scope)))))

(define (tools-visible . fields)
  "The schemas the prompt shows for this step. The same admission that this uses is the one
   `tools-call` enforces."
  (let ((s (field fields 'step)))
    (map tool-schema (filter (lambda (t) (admitted? t s)) registry))))

;; ---------------------------------------------------------------------------
;; Calling
;; ---------------------------------------------------------------------------

(define (tools-call . fields)
  "Call a tool by name. Refused when the name was not visible; a failure when the tool ran and
   failed."
  (let* ((n (field fields 'name))
         (args (or (field fields 'arguments) '()))
         (s (field fields 'step))
         (tool (find (lambda (t) (eq? (tool-name t) n)) registry)))
    (cond
     ((not tool)
      (deny (list (cons 'reason 'unknown-tool) (cons 'name n))))
     ((not (admitted? tool s))
      (deny (list (cons 'reason 'not-admitted) (cons 'name n))))
     (else
      (catch #t
        (lambda ()
          (let ((value ((tool-execute tool) (list (cons 'name n) (cons 'arguments args)))))
            (result-content value)))
        (lambda (key . args')
          (result-error (list (cons 'reason key) (cons 'detail args')))))))))
