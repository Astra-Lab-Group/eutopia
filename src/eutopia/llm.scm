;;; eutopia-llm — the provider-neutral call.
;;;
;;; Written from docs/reference/model.md. The layer speaks one vocabulary of messages and
;;; content blocks, streams events, reports a closed set of failures, and does not know that
;;; tools exist: it returns a tool call as a block, and interpreting it belongs to the loop.

(define-module (eutopia llm)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-9)
  #:use-module (srfi srfi-13)
  #:use-module (ice-9 format)
  #:export (
            component-provides component-version component-config
            llm-effect-body llm-service
            llm-call llm-configure! llm-window llm-models llm-register-format! llm-build-provider
            llm-resolved-formats
            text-block tool-call-block tool-result-block
            llm-message
            block-text block-tool-call block-kind block-payload block?
            message-role message-content
            failure? failure-kind-of failure-message-of
            closed-failure-kinds make-failure
            llm-usage
            ;; the keyword forms the contract is written in
            messages tools window on-event role content id name arguments
            prompt completion cache-read))

(define-syntax messages
  (syntax-rules () ((_ value) (list 'messages value))))
(define-syntax tools
  (syntax-rules () ((_ value) (list 'tools value))))
(define-syntax window
  (syntax-rules () ((_ value) (list 'window value))))
(define-syntax on-event
  (syntax-rules () ((_ value) (list 'on-event value))))
(define-syntax role
  (syntax-rules () ((_ value) (list 'role value))))
(define-syntax content
  (syntax-rules () ((_ value) (list 'content value))))
(define-syntax id
  (syntax-rules () ((_ value) (list 'id value))))
(define-syntax name
  (syntax-rules () ((_ value) (list 'name value))))
(define-syntax arguments
  (syntax-rules () ((_ value) (list 'arguments value))))
;; model.md §Usage writes a usage event as `(llm-usage (prompt …) (completion …) (cache-read …))`;
;; these are the keywords that form is written in.
(define-syntax prompt
  (syntax-rules () ((_ value) (list 'prompt value))))
(define-syntax completion
  (syntax-rules () ((_ value) (list 'completion value))))
(define-syntax cache-read
  (syntax-rules () ((_ value) (list 'cache-read value))))

(define (field fields key)
  "The value of KEY in the keyword fields, or #f. A caller may pass a plain value where a
   field list is expected, and the list may hold values that are not keyword pairs; only the
   matching keyword is read."
  (and (list? fields)
       (let ((p (assq key (filter pair? fields))))
         (and p (cadr p)))))

;; model.md §The window of a model: "The window arrives with the configuration, and this
;; layer holds the only default... when the configuration does not state one, this layer's
;; own applies. No other component has a default that could disagree with it."
;;
;; One default, here, and one statement that overrides it. A window written in a second
;; place would be a second source of truth, and the two would disagree the moment either
;; changed.
;; The deployment's window, used until one is stated. A single value, stated once.
(define *default-window* 200000)

;; The provider and configuration belong to a load of this component, not to the module.
;; A module-level pair would make two loads the same load: a second deployment configuring
;; its own provider would reconfigure the first.
(define (llm-make)
  "One load's provider, configuration and credential resolver."
  (vector #f '() #f))

(define (llm-provider-of m) (vector-ref m 0))
(define (llm-config-of m) (vector-ref m 1))
(define (llm-set-provider! m p) (vector-set! m 0 p))
(define (llm-set-config! m c) (vector-set! m 1 c))
;; model.md §Providers: "The layer resolves a reference through a resolver the harness
;; installs." The resolver belongs to the load, so a provider configured later — after the
;; harness is running — resolves through the same procedure.
(define (llm-resolver-of m) (vector-ref m 2))
(define (llm-set-resolver! m r) (vector-set! m 2 r))

;; The load a call belongs to, as a dynamic parameter. A service closes over its load and
;; calls run inside it, so two loads never see each other's provider. A deployment that
;; calls `llm-configure!` outside any binding gets the default load below.
(define current-load-param
  (make-parameter #f))

(define default-load (llm-make))

(define (current-load)
  (or (current-load-param) default-load))

(define (llm-configure! provider . config)
  "Set the provider and the configuration these calls use. A provider is a value the
   deployment holds, not a component: model.md's interface has no `config` argument on
   the call, so the layer must be told once rather than on every call.

   CONFIG is a list of fields, each `(key value)`, the same shape
   `agent-loop-configure!` takes."
  (let ((m (current-load)))
    (llm-set-provider! m provider)
    (llm-set-config! m config))
  (list 'configured))

(define (configured-window)
  "The window the configuration states, or #f."
  (let* ((m (current-load))
         (config (llm-config-of m))
         (p (and (list? config) (assq 'window (filter pair? config)))))
    (and p (pair? (cdr p)) (cadr p))))

(define (model-entry entry)
  "One model of the `models` entry, with its fields flattened: the document writes each field
as `(key value)`, so the value is `cadr` of the pair."
  (if (not (list? entry))
      entry
      (map (lambda (p) (and (pair? p) (cons (car p) (and (pair? (cdr p)) (cadr p)))))
           entry)))

(define (llm-models)
  "The models the deployment offers: the `models` entry of this load's configuration, or ().

   protocol.md §Models: a model in that list carries its own description (provider, window,
   reasoning efforts, label); the deployment's document names it. This layer holds the list
   and does not invent one: a deployment that names no models offers none."
  (let* ((m (current-load))
         (config (llm-config-of m))
         (named (and (list? config) (config-field config 'models))))
    (if (list? named) (map model-entry named) '())))

(define (llm-window)
  "The window this call travels with: the configured model's when the configuration
   names one, this layer's default when it does not.

   A zero, a negative and a non-integer window are reported when the configuration
   is read, not when a call is made."
  (let ((w (or (configured-window) *default-window*)))
    (unless (and (exact-integer? w) (positive? w))
      (error "llm: the window is a positive integer" w))
    w))

;; ---------------------------------------------------------------------------
;; Formats
;; ---------------------------------------------------------------------------

;; model.md §Providers: "A format is registered, not hard-coded ... The built-in four arrive
;; through the same call." The table is a parameter rather than a module variable so that a
;; load which registers a format does not hand it to the next one: registration belongs to the
;; load that asked for it.
(define default-formats '())
(define current-formats (make-parameter default-formats))

(define (llm-register-format! name implementation)
  "Register NAME's implementation: a procedure taking a request and returning a reply.

   The implementation is registered, not stored as the provider. A provider is built from the
   entry's values by `llm-build-provider`; what is registered here is the shape of one format,
   and two entries naming it build two providers."
  (current-formats (cons (cons name implementation) (current-formats)))
  (list 'registered name))

;; model.md: "The format that serves it is held for the life of the load." A provider is built
;; once and its format is decided once; what was decided is readable so a surface can say it.
(define default-resolved '())
(define current-resolved (make-parameter default-resolved))

(define (llm-resolved-formats)
  "What this load resolved: one entry per endpoint whose format was found rather than named."
  (current-resolved))

;; model.md §Providers: "The modules that supply formats are named in the entry, and loading
;; them is this layer's work. An instance document is read, not run, so it cannot load a module
;; for itself." The built-in module is the default, which is what lets a document ask for
;; `chat-completion` without saying where it lives.
(define default-formats-modules '((eutopia llm formats)))

(define (one-module? value)
  "Whether VALUE names one module rather than a list of them."
  (and (pair? value) (every symbol? value)))

(define (formats-modules config)
  (let ((named (config-field config 'formats-module)))
    (cond ((not named) default-formats-modules)
          ((one-module? named) (list named))
          (else named))))

(define (load-formats modules)
  "Load every module in MODULES, so the formats they register are in the table.

   A module that cannot be found is reported by name: the entry asked for it, and a format that
   silently does not exist is worse than one that fails before a task starts."
  (for-each
   (lambda (name)
     (let ((module (catch #t
                     (lambda () (resolve-module name #:ensure #f))
                     (lambda (key . args) #f))))
       (unless module (throw 'llm-no-formats-module name))))
   modules))

(define (config-field config key)
  "CONFIG's value for KEY, or #f. CONFIG is a list of `(key value)` pairs, the shape
   `llm-configure!` takes."
  (let ((p (and (list? config) (assq key (filter pair? config)))))
    (and p (pair? (cdr p)) (cadr p))))

(define (credential-reference? value)
  "Whether VALUE names a source rather than carrying one."
  (and (string? value)
       (or (string-prefix? "env:" value)
           (string-prefix? "keyring:" value))))

(define (credential-value config load)
  "The credential for one request.

   model.md §Providers: \"it resolves per request\" — a reference is looked up each time, so a
   rotated value reaches the next call and a provider configured while the harness runs resolves
   through the same procedure as one configured at boot."
  (let ((credential (config-field config 'credential)))
    (if (credential-reference? credential)
        (let ((resolver (llm-resolver-of load)))
          (unless resolver
            (throw 'llm-no-resolver credential))
          (resolver credential))
        credential)))

(define* (llm-build-provider config #:optional (load #f))
  "Build the provider the entry in CONFIG describes: the format it names, shaped around the
   endpoint, model and credential it carries.

   A format nobody registered is an error rather than a format this layer tries instead. A
   provider that cannot be built must not exist as one that quietly speaks something else,
   and the error is raised where the provider is built — before any request is made — so a
   deployment learns of it before it can be billed for a call."
  ;; model.md §Providers: loading the modules is what fills the table. It happens here, once per
  ;; build, so a document that names a format but no module still finds the built-in four.
  (load-formats (formats-modules config))
  (let* ((named (config-field config 'format))
         (endpoint (config-field config 'endpoint))
         (model (config-field config 'model))
         (format-name
          (if (eq? named 'auto)
              (resolve-auto config (current-formats) endpoint model)
              named))
         (implementation (and format-name
                              (let ((p (assq format-name (current-formats))))
                                (and p (cdr p))))))
    (unless implementation
      (throw 'llm-unknown-format format-name))
    (when (eq? named 'auto)
      (current-resolved (acons endpoint format-name (current-resolved))))
    ;; The effect body resolves a credential reference before the provider is built, so what
    ;; travels here is a value. A provider that needs one asks for one; this layer does not
    ;; read the environment to find it.
    (let ((load (or load (current-load)))
          (auth (config-field config 'auth))
          (auth-header (config-field config 'auth-header))
          (auth-query (config-field config 'auth-query)))
      (lambda (request)
        (let* ((overrides (filter (lambda (p)
                                    (and (pair? p)
                                         (memq (car p) '(model reasoning))))
                                  request))
               (base (list (cons 'endpoint endpoint)
                           (cons 'model model)
                           (cons 'credential (credential-value config load))
                           ;; model.md §Providers: `auth` names the form, and the placement is
                           ;; the entry's to name when the vendor differs. Both travel to the
                           ;; format, which is the layer that writes a header.
                           (cons 'auth auth)
                           (cons 'auth-header auth-header)
                           (cons 'auth-query auth-query))))
          ;; protocol.md §Models: a session's model is its own choice, and it wins over the
          ;; deployment's configured model. The request's own fields come first so a lookup
          ;; finds them, and the configuration's values stay behind as the default.
          (implementation (append overrides base request)))))))

;; ---------------------------------------------------------------------------
;; Content blocks
;; ---------------------------------------------------------------------------

;; model.md §One vocabulary: "A message is a sequence of content blocks." A provider maps its
;; wire format onto these; nothing else in the harness sees a provider's shape.
(define-record-type <block>
  (make-block kind payload)
  block?
  (kind    block-kind)
  (payload block-payload))

(define (text-block value)
  "A block carrying text. The provider-neutral name for what a model said."
  (make-block 'text value))

(define (tool-call-block . fields)
  "A block carrying a tool call. The model layer produces it and does not act on it."
  (make-block 'tool-call
              (list (cons 'id (field fields 'id))
                    (cons 'name (field fields 'name))
                    (cons 'arguments (field fields 'arguments)))))

(define (tool-result-block . fields)
  (make-block 'tool-result (list (cons 'id (field fields 'id))
                                 (cons 'content (field fields 'content)))))

(define (message-role m)
  "The role a message carries, or #f if M is not a message."
  (and (block? m) (eq? (block-kind m) 'message)
       (let ((p (assq 'role (block-payload m)))) (and p (cdr p)))))

(define (message-content m)
  "The content blocks a message carries, or #f if M is not a message.

   A message is a block whose payload holds a role and a block list. Reading it here keeps
   the shape of a message private to this layer: a loop asks for the blocks, not for the
   association list that happens to hold them."
  (and (block? m) (eq? (block-kind m) 'message)
       (let ((p (assq 'content (block-payload m)))) (and p (cdr p)))))

(define (block-text b)
  (and (block? b) (eq? (block-kind b) 'text) (block-payload b)))

(define (block-tool-call b)
  "The call a block carries, or #f. A loop reads this; the model layer never dispatches it."
  (and (block? b) (eq? (block-kind b) 'tool-call) (block-payload b)))

(define (llm-message . fields)
  (make-block 'message (list (cons 'role (field fields 'role))
                             (cons 'content (field fields 'content)))))

;; ---------------------------------------------------------------------------
;; Failures: a closed set
;; ---------------------------------------------------------------------------

;; model.md: "An error is one of a closed set — refused, rate-limited, context-too-long,
;; transport failure — never a provider's prose passed through."
(define closed-failures '(refused rate-limited context-too-long transport))

(define (closed-failure-kinds)
  "The set a failure can be drawn from. model.md makes it closed so a caller can branch on it."
  closed-failures)

(define-record-type <failure>
  (make-failure kind detail)
  failure?
  (kind   failure-kind)
  (detail failure-message))

(define (failure-kind-of f) (failure-kind f))
(define (failure-message-of f) (failure-message f))

(define (resolve-auto config registered endpoint model)
  "The format that serves MODEL at ENDPOINT, tried in the order the entry lists them.

   model.md §Finding which format an endpoint speaks: an entry that names `formats` narrows what
   is tried, and an entry that names none has every registered format tried. A probe that
   nothing answers is a failure naming what each format said, and one that more than one answers
   is a failure naming them. Neither is a tie to break — the deployment asked a question and
   this layer answers it or reports why it cannot."
  (let* ((narrowed (config-field config 'formats))
         (candidates (if (and (list? narrowed) (pair? narrowed))
                         (filter-map (lambda (n) (and (assq n registered) (cons n (cdr (assq n registered)))))
                                     narrowed)
                         registered))
         (answers (fold-right
                   (lambda (candidate acc)
                     (let ((name (car candidate)) (impl (cdr candidate)))
                       (catch #t
                         (lambda ()
                           (let ((reply (impl (list (cons 'endpoint endpoint)
                                                    (cons 'model model)
                                                    (cons 'probe #t)))))
                             (if (failure? reply)
                                 (append acc (list (list name 'no (failure-message-of reply))))
                                 (append acc (list (list name 'yes reply))))))
                         (lambda (key . args)
                           (append acc (list (list name 'no (format #f "~a" key))))))))
                   '()
                   candidates)))
    (let ((serving (filter (lambda (p) (eq? (cadr p) 'yes)) answers)))
      (cond
       ((null? serving)
        (throw 'llm-no-format endpoint (map (lambda (p) (cons (car p) (caddr p))) answers)))
       ((null? (cdr serving))
        (car (car serving)))
       (else
        (throw 'llm-ambiguous-format (map car serving)))))))


(define (llm-usage . fields)
  "A usage event: what the provider counted for this call.

   `prompt` and `completion` are the tokens in and out. `cache-read` is the count the
   provider served from its prompt cache, and it is present only when the provider reported
   one: a provider that does not say answers no `cache-read` at all, because a zero and a
   silent provider are different facts (model.md §Usage).

   The event carries `event` like every other stream event does, so a reader can tell a
   usage report from a message by its kind rather than by its fields."
  (let ((cache (field fields 'cache-read)))
    (append (list (cons 'event 'usage)
                  (cons 'prompt (field fields 'prompt))
                  (cons 'completion (field fields 'completion)))
            (if cache (list (cons 'cache-read cache)) '()))))

;; ---------------------------------------------------------------------------
;; The call
;; ---------------------------------------------------------------------------


;; model.md §Retry: "rate-limited | Yes, after a delay", "transport | Yes, after a
;; delay". The other two kinds are not retried: a refusal is an answer, and a
;; context-too-long request is unchanged by being sent again.
(define retryable-kinds '(rate-limited transport))

;; model.md §Retry: "A call is attempted at most three times. The bound is this layer's,
;; not a deployment's: it is what makes 'a failed call' a finite answer."
(define *max-attempts* 3)

;; The wait between attempts. model.md fixes the bound and says a retry follows a delay;
;; how long that wait is belongs here with the rest of the layer's own behaviour.
;; `sleep` takes whole seconds in Guile, so the delay is counted in microseconds.
(define *retry-delay-us* 50000)

(define (select-provider config)
  "The provider to use. A provider is a value of the deployment rather than a component: this
   layer holds it and adapts nothing itself. A call may name one; otherwise the configured
   one is used, which is what lets the layer's interface stay as model.md describes it."
  (or (let ((p (and (list? config) (assq 'provider (filter pair? config)))))
        (and p (procedure? (cadr p)) (cadr p)))
      (llm-provider-of (current-load))))

(define (output-event? event)
  "Whether EVENT carries something the model produced. A `usage` or `done` event reports
   about the call; a `text` or `tool-call` event is the call's output, and once one has
   been delivered the call has had an effect on the conversation.

   An event is either an alist keyed `event`, or a plain list whose head is the kind.
   `assq` needs the first shape and raises on the second, so the shape is decided before
   anything is looked up."
  (let ((kind (cond ((not (pair? event)) #f)
                    ((and (list? event) (every pair? event))
                     (let ((p (assq 'event event))) (and p (cdr p))))
                    (else (car event)))))
    (memq kind '(text tool-call))))

(define (llm-call . fields)
  "Call the model. Emits events through `on-event` as they arrive, and returns the final
   message or a failure from the closed set.

   The window travels with the request and comes from this layer's configuration; a
   caller that restates one is ignored, because the configuration is the source."
  (let* ((provider (select-provider (or (field fields 'config) '())))
         (msgs (or (field fields 'messages) '()))
         (tools-supplied (or (field fields 'tools) '()))
         (emit (or (field fields 'on-event) (lambda (event) #t))))
    (if (not provider)
        (make-failure 'transport "no provider is configured")
        (let attempt ((n 1) (produced? #f))
          (let* ((emit (or (field fields 'on-event) (lambda (event) #t)))
                 (seen (lambda (event)
                         (when (output-event? event) (set! produced? #t))
                         (emit event)))
                 (result
                  (catch #t
                    (lambda ()
                      (let ((request (append
                                      (list (cons 'messages msgs)
                                            (cons 'tools tools-supplied)
                                            (cons 'window (llm-window))
                                            (cons 'on-event seen))
                                      ;; protocol.md §Models: a session's model is the
                                      ;; session's own choice, and it travels with the call
                                      ;; so the deployment's configured model is what
                                      ;; applies when nothing chose one. A request-level
                                      ;; value wins over the configured one in the
                                      ;; provider below.
                                      (if (field fields 'model)
                                          (list (cons 'model (field fields 'model)))
                                          '())
                                      (if (field fields 'reasoning)
                                          (list (cons 'reasoning (field fields 'reasoning)))
                                          '()))))
                        (let ((reply (provider request)))
                          (seen (list (cons 'event 'done)))
                          reply)))
                    (lambda (key . args)
                      (make-failure (if (memq key closed-failures) key 'transport)
                                    (format #f "~a: ~a" key args))))))
            (cond
             ((not (failure? result)) result)
             ;; model.md §Retry: "A retry never repeats a call that produced output."
             ((not (memq (failure-kind-of result) retryable-kinds)) result)
             ((or produced? (>= n *max-attempts*)) result)
             (else
              (usleep *retry-delay-us*)
              (attempt (+ n 1) produced?))))))))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-llm))
(define (component-version) "0.3.1")

;; What this component's configuration fields are, for a settings surface to draw
;; (configuration.md §What a field accepts): a field's kind, and the values a choice admits.
;; A field not named here is one the surface draws as text.
(define (component-config)
  (let* ((built-in '("auto" "chat-completion" "responses" "anthropic" "google"))
         ;; A format is registered, not hard-coded (model.md §Providers): the deployment may
         ;; register one of its own, and that name is as good a choice as the built-in four.
         ;; The registry this load holds is read here, so a surface offers what is in use.
         (registered (map (lambda (p) (if (symbol? (car p))
                                          (symbol->string (car p))
                                          (car p)))
                          (current-formats)))
         (choices (delete-duplicates (append built-in registered))))
    `((format          ((type select) (choices ,@choices)))
      (auth            ((type select) (choices ("api-key" "oauth"))))
      (endpoint        ((type text)))
      (model           ((type text)))
      (window          ((type number)))
      (credential      ((type credential)))
      (formats         ((type list)))
      (formats-module  ((type list)))
      (models          ((type list))))))

(define (llm-service load)
  "What a consumer of this component may call. The load carries the provider and the
   configuration, so a consumer holding one service cannot reconfigure another."
  (list 'service
        (cons 'call (lambda args (parameterize ((current-load-param load))
                                   (apply llm-call args))))
        ;; The provider a caller wires into a loop: a procedure of one request, answering with
        ;; one reply. `call` takes fields and dispatches through this layer; a loop needs the
        ;; provider itself, and handing it `call` would put this layer in the middle twice —
        ;; once as the loop's provider and once as the callee — which drops the request's
        ;; fields on the second trip.
        (cons 'provider (lambda () (llm-provider-of load)))
        (cons 'resolver! (lambda (procedure)
                           (llm-set-resolver! load procedure)))
        (cons 'window (lambda args (parameterize ((current-load-param load))
                                     (apply llm-window args))))
        (cons 'models (lambda args (parameterize ((current-load-param load))
                                     (apply llm-models args))))
        (cons 'configure! (lambda (provider . config)
                            (parameterize ((current-load-param load))
                              (apply llm-configure! provider config))))))

(define (llm-effect-body ctx config)
  "The component's effect body. The load is created here, so two loads are two providers.

   model.md §Providers: \"A provider is an entry in `config`, not a component.\" The entry is
   built here, once, from the format it names and the values it carries — so a document that
   names a format nobody registered fails at activation rather than at the first task, before
   the deployment can be billed for a call."
  (let ((load (llm-make)))
    (when (pair? config)
      (llm-set-config! load config)
      ;; A configuration with no format names no provider: there is nothing to build, and this
      ;; layer does not invent one. `llm-call` reports `no-provider` when asked to speak.
      (let ((format (config-field config 'format)))
        (when format
          (llm-set-provider! load (llm-build-provider config load)))))
    (ctx-provide ctx 'eutopia-llm (llm-service load))))
