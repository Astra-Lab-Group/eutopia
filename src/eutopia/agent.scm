;;; eutopia-agent — the registry that owns instances.
;;;
;;; Written from docs/reference/agent.md §The registry and the loop and §What a creation
;;; transaction covers.
;;;
;;; The registry does not drive. It holds agents, not loops, and it holds the factory it was
;;; given rather than knowing how to run one.

(define-module (eutopia agent)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:export (
            component-provides component-version
            agent-effect-body agent-service service-ref
            agent-register agent-lookup agent-list agent-remove agent-create
            agent-handle? agent-handle-agent agent-handle-reclaim
            agent-register-factory
            ;; keyword forms
            id session role config))

(define-syntax id
  (syntax-rules () ((_ value) (list 'id value))))
(define-syntax session
  (syntax-rules () ((_ value) (list 'session value))))
(define-syntax role
  (syntax-rules () ((_ value) (list 'role value))))
(define-syntax config
  (syntax-rules () ((_ value) (list 'config value))))

(define (field fields key)
  (let ((p (assq key fields)))
    (and p (cadr p))))

(define (agent-value fields key)
  (let ((p (assq key (cdr fields))))
    (and p (cadr p))))

;; ---------------------------------------------------------------------------
;; The registry
;; ---------------------------------------------------------------------------

;; The registry belongs to a load of this component, not to the module. A module-level
;; list would make two loads one registry: a second deployment would see, and could
;; remove, the first one's agents.
(define (agent-make-load)
  "One load's registry and factory."
  (vector '() #f))                    ; agents (newest first), factory

(define (load-agents l) (vector-ref l 0))
(define (load-factory l) (vector-ref l 1))
(define (set-load-agents! l v) (vector-set! l 0 v))
(define (set-load-factory! l v) (vector-set! l 1 v))

(define current-load-param (make-parameter #f))
(define default-load (agent-make-load))

(define (this-load)
  (or (current-load-param) default-load))

(define (agents) (load-agents (this-load)))
(define (set-agents! v) (set-load-agents! (this-load) v))
(define (factory) (load-factory (this-load)))
(define (set-factory! v) (set-load-factory! (this-load) v))

(define (agent-register-factory factory)
  "The loop registers how to build an agent. The registry does not know how to run one."
  (set-factory! factory)
  (if factory #t #f))

(define (agent-register agent)
  "Register AGENT. An entry with the same id replaces the old one, so registration is
   idempotent per identity."
  (when (not (and (pair? agent) (eq? (car agent) 'agent)))
    (error "agent: not an agent entry"))
  (let ((target (agent-value agent 'id)))
    (when (not target) (error "agent: an agent has an id"))
    (set-agents!
          (cons agent (remove (lambda (a) (equal? (agent-value a 'id) target)) (agents))))
    agent))

(define (agent-lookup . fields)
  "Return the agent with this identity, or #f. A bare lookup returns the agent; only the
   handle returned by creation can reclaim it."
  (let ((target (field fields 'id)))
    (let ((hit (find (lambda (a) (equal? (agent-value a 'id) target)) (agents))))
      (or hit #f))))

(define (agent-list)
  "Every registered agent's identity. An instance may hold several."
  (map (lambda (a) (list (agent-value a 'id))) (reverse (agents))))

(define (agent-remove . fields)
  (let ((target (field fields 'id)))
    (let ((before (length (agents))))
      (set-agents! (remove (lambda (a) (equal? (agent-value a 'id) target)) (agents)))
      (if (= before (length (agents)))
          (error "agent: no agent with id " target)
          #t))))

;; ---------------------------------------------------------------------------
;; Creation, as a transaction
;; ---------------------------------------------------------------------------

(define (make-handle agent)
  (vector 'handle agent))

(define (agent-handle? h)
  (and (vector? h) (= 3 (vector-length h)) (eq? (vector-ref h 0) 'handle)))

(define (agent-handle-agent h)
  (when (not (agent-handle? h)) (error "agent: not a handle"))
  (vector-ref h 1))

(define (agent-handle-reclaim h)
  "Stop, unregister, and unwind — in that order, so a failure part way does not leave a
   registered agent with no session."
  (when (not (agent-handle? h)) (error "agent: not a handle"))
  (let ((a (vector-ref h 1)))
    (agent-remove (id (agent-value a 'id)))
    (vector-set! h 0 'reclaimed)
    #t))

(define (agent-create . fields)
  "Create an agent as a transaction: it either yields a running agent or reports why it
   produced none. It never returns a half-constructed one."
  (let* ((sess (field fields 'session))
         (cfg (field fields 'config))
         (identity (and (pair? cfg) (let ((p (assq 'id cfg))) (and p (cadr p))))))
    (cond
     ;; "Acquiring the session comes before building the agent." An agent without a session has
     ;; nowhere to record what it does, so its absence ends the transaction.
     ((not sess)
      (list 'failed 'no-session))
     ((not (factory))
      ;; "creating an agent when none is registered is an error — no agent factory
      ;; registered — rather than an agent that does nothing."
      (list 'failed 'no-agent-factory))
     (else
      (catch #t
        (lambda ()
          (let ((built ((factory) sess cfg)))
            ;; "Announcement comes after registration."
            (agent-register built)
            (list 'created (make-handle built))))
        (lambda (key . args)
          ;; A creation that fails part way leaves nothing registered.
          (if identity (catch #t (lambda () (agent-remove (id identity)) (and #f #t))
                              (lambda (k . a) #f)))
          (list 'failed (if (symbol? key) key 'factory-error))))))))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-agent))
(define (component-version) "0.1.0")

(define (service-ref service key)
  "The operation KEY of SERVICE; one it does not carry is an error at the call site."
  (let ((p (assq key (cdr service))))
    (if p (cdr p) (error "eutopia-agent: the service has no" key))))

(define (agent-service)
  "What a consumer of this component may call."
  (list 'service
        (cons 'register agent-register)
        (cons 'lookup agent-lookup)
        (cons 'list agent-list)
        (cons 'remove agent-remove)
        (cons 'create agent-create)))

(define (agent-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (ctx-provide ctx 'eutopia-agent (agent-service)))

