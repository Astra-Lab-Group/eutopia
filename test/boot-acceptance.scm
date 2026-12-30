;;; eutopia-boot-acceptance — a document path becomes an answer.
;;;
;;; The per-repository checks prove each component against its own contract, and
;;; `acceptance.scm` proves the loop with a procedure handed to it. Neither proves the thing
;;; 0.1.0's first condition asks for: that a document a user writes produces a harness that
;;; answers a task. This drives that path with nothing injected — the components come from the
;;; document, the model from a registered format, and the answer through the shell.
;;;
;;; The format is scripted because the run must work with no key, no network and no cost. It
;;; goes through the same registration a built-in format would, so what is proved is the whole
;;; path rather than a shortcut around it.

(use-modules (srfi srfi-1)
             (ice-9 format))

(add-to-load-path "../eutopia/src")
(add-to-load-path "../eutopia-cordis/src")
(add-to-load-path "../eutopia-cli/src")
(add-to-load-path "../eutopia-tools/src")

(use-modules (eutopia service)
             (eutopia cordis)
             (eutopia assembly)
             (eutopia llm)
             (eutopia agent)
             (eutopia agent-loop)
             (eutopia session)
             (eutopia program)
             (eutopia cli))

(define passed 0)
(define failed 0)

(define (check-that name thunk)
  (let ((result (catch #t thunk (lambda (key . args) (cons 'raised (cons key args))))))
    (cond
     ((eq? result #t) (set! passed (+ 1 passed)) (format #t "ok   ~a~%" name))
     (else (set! failed (+ 1 failed))
           (format #t "FAIL ~a~%     got: ~s~%" name result)))))

(define (assq-ref alist key)
  (let ((p (and (list? alist) (assq key (filter pair? alist)))))
    (and p (cdr p))))

;; ---------------------------------------------------------------------------
;; The document a user writes
;; ---------------------------------------------------------------------------

(define no-module-path
  (string-append (or (getenv "TMPDIR") "/tmp") "/eutopia-boot-no-module.scm"))

(define no-llm-path
  (string-append (or (getenv "TMPDIR") "/tmp") "/eutopia-boot-no-llm.scm"))

(define document-path
  (string-append (or (getenv "TMPDIR") "/tmp") "/eutopia-boot-acceptance.scm"))

;; One instance, one model, one loop. `format scripted` is where a deployment writes
;; `format chat-completion`: the entry names a format and the layer builds the provider from
;; the entry's values.
(define (write-document!)
  (call-with-output-file document-path
    (lambda (port)
      (display "(ipsitas\n" port)
      (display "  (name \"boot\") (role executor)\n" port)
      (display "  (components\n" port)
      (display "    (component (id session) (name eutopia-session) (version \"0.2.0\"))\n" port)
      (display "    (component (id agent) (name eutopia-agent) (version \"0.1.0\"))\n" port)
      (display "    (component (id loop) (name eutopia-agent-loop) (version \"0.2.0\"))\n" port)
      (display "    (component (id llm) (name eutopia-llm) (version \"0.3.1\")\n" port)
      (display "               (config ((format scripted)\n" port)
      (display "                        (model \"scripted-model\")\n" port)
      (display "                        (endpoint \"memory://\")\n" port)
      (display "                        (window 200000))))))\n" port))))

;; ---------------------------------------------------------------------------
;; The format the document names
;; ---------------------------------------------------------------------------

(define (scripted-format request)
  ;; The credential reaches a format as a value: model.md says this layer resolves a reference
  ;; and the provider never reads a store. Echoing it is how the test sees which value arrived.
  (let ((credential (assq-ref request 'credential)))
    (llm-message (list 'role 'assistant)
                 (list 'content
                       (list (text-block
                              (string-append "answered by "
                                             (or (assq-ref request 'model) "?")
                                             (if credential
                                                 (string-append " with " credential)
                                                 ""))))))))

;; ---------------------------------------------------------------------------
;; Reading a service from a running instance
;; ---------------------------------------------------------------------------

(define (service-of instance key)
  (service-ref (ctx-ref (assembly-instance-root instance) key) key))

;; ---------------------------------------------------------------------------
;; The run
;; ---------------------------------------------------------------------------

(write-document!)
(llm-register-format! 'scripted scripted-format)

;; assembly.md §What a component is: a component's effect body is what makes its service
;; usable by the deployment that loaded it. `agent-create` is a transaction that needs a
;; factory, and nothing else registers one — so an assembled instance must be able to create
;; an agent, or the document has assembled components that cannot do the thing they exist for.
(check-that "an assembled instance can create an agent"
  (lambda ()
    (let* ((instance (assembly-load (list 'path document-path)))
           (root (assembly-instance-root instance))
           (agent-svc (ctx-ref root 'eutopia-agent))
           (session-svc (ctx-ref root 'eutopia-session))
           (llm-svc (ctx-ref root 'eutopia-llm))
           (created (apply (service-ref agent-svc 'create)
                           (list (list 'session (apply (service-ref session-svc 'open)
                                                       (list (list 'id "probe"))))
                                 (list 'config (list (list 'id 'probe-agent)))))))
      (assembly-stop instance)
      (eq? (car created) 'created))))

(check-that "a document path becomes a running instance"
  (lambda ()
    (let ((instance (assembly-load (list 'path document-path))))
      (and (assembly-instance? instance)
           (pair? (assembly-instance-components instance))
           (begin (assembly-stop instance) #t)))))

;; The first of 0.1.0's conditions, in full: the document assembles the components, the
;; model layer builds its provider from what the document says, and the answer reaches the
;; shell's answer port.
;; program.md §The program is not a component: "`boot` is the program's entry, and it is a
;; procedure, not a component. It takes a document path and returns a procedure of one task."
(check-that "a document path becomes a procedure of one task"
  (lambda ()
    (let ((run (boot document-path)))
      (procedure? run))))

;; program.md: "The answer is what the model produced. The program does not reformat it."
(check-that "that procedure answers a task with the model's answer"
  (lambda ()
    (let ((run (boot document-path)))
      (equal? (run "what is this") "answered by scripted-model"))))

;; program.md: "A document that cannot produce a running harness fails before a task starts.
;; A component no module provides ... is reported at boot."
(check-that "a document naming a component no module provides fails at boot"
  (lambda ()
   (call-with-output-file no-module-path
    (lambda (port)
      (display "(ipsitas\n" port)
      (display "  (name \"broken\") (role executor)\n" port)
      (display "  (components\n" port)
      (display "    (component (id x) (name eutopia-nobody-provides-this) (version \"0.1.0\"))))\n" port)))
  (catch 'composition-missing
    (lambda () (boot no-module-path) #f)
    (lambda (key . args) #t))))

;; program.md: "A document that cannot produce a running harness fails before a task starts.
;; ... each is reported at boot". A document that names a loop but no model assembles fine and
;; still cannot answer: the report names the service that is missing, so the deployment knows
;; which component to add rather than that something is wrong.
(check-that "a document missing a component names the service it lacks"
  (lambda ()
    (call-with-output-file no-llm-path
      (lambda (port)
        (display "(ipsitas\n" port)
        (display "  (name \"no-llm\") (role executor)\n" port)
        (display "  (components\n" port)
        (display "    (component (id session) (name eutopia-session) (version \"0.2.0\"))\n" port)
        (display "    (component (id agent) (name eutopia-agent) (version \"0.1.0\"))\n" port)
        (display "    (component (id loop) (name eutopia-agent-loop) (version \"0.2.0\"))))\n" port)))
    (catch 'program-no-service
      (lambda () (boot no-llm-path) #f)
      (lambda (key expected . args) (eq? expected 'eutopia-llm)))))

;; program.md: "It carries no default instance. There is no document built in ... a path that
;; names nothing is an error before anything starts."
(check-that "a path with no document is an error at boot"
  (lambda ()
    (catch #t
      (lambda () (boot "/nonexistent/instance.scm") #f)
      (lambda (key . args) #t))))

(check-that "the document's components answer a task through the shell"
  (lambda ()
    (let* ((instance (assembly-load (list 'path document-path)))
           (root (assembly-instance-root instance))
           (agent-svc (ctx-ref root 'eutopia-agent))
           (loop-svc (ctx-ref root 'eutopia-agent-loop))
           (session-svc (ctx-ref root 'eutopia-session))
           (llm-svc (ctx-ref root 'eutopia-llm))
           (answer (open-output-string))
           (progress (open-output-string))
           ;; The engine a deployed program builds: one task in, one answer out.
           (engine (lambda (text)
                     ;; `open` takes fields, and a record is a value the caller holds.
                     ;; Fields are two-element lists `(key value)`, not dotted pairs: the
                     ;; layers read them with `(cadr p)`.
                     (let* ((record (apply (service-ref session-svc 'open)
                                           (list (list 'id "boot-task"))))
                            (created (apply (service-ref agent-svc 'create)
                                            (list (list 'session record)
                                                  (list 'config (list (list 'id 'a1)))))))
                       (unless (eq? (car created) 'created)
                         (error "the agent was not created" created))
                       ;; `create` yields a handle; the loop drives the agent inside it.
                       ;; agent.md §Where the provider comes from: the loop is given the
                       ;; model service's call. Connecting the two is the composition's work.
                       ((service-ref loop-svc 'configure!)
                        (list 'provider ((service-ref llm-svc 'provider)))
                        ;; The window is a number, not the operation that reports it: the
                        ;; loop hands it to the model layer, which checks it is a positive
                        ;; integer. `service-ref` alone would pass a procedure.
                        (list 'window ((service-ref llm-svc 'window))))
                       (let* ((h (cadr created)))
                         (let* ((entry (agent-handle-agent h)))
                         (apply (service-ref loop-svc 'start) entry (list (list 'task text)))
                         ;; The step reports `done` carrying a conclusion or a failure. The
                         ;; shell's job is the answer, so the conclusion is unwrapped here
                         ;; rather than handed on as a tagged list.
                         (let ((outcome ((service-ref loop-svc 'step) entry)))
                           (if (eq? (car (cadr outcome)) 'concluded)
                               (cadr (cadr outcome))
                               (cadr outcome))))))))
           (status (cli-run "what is this" #:engine engine
                            #:answer-port answer #:progress-port progress)))
      (assembly-stop instance)
      (and (equal? status 0)
           (equal? (get-output-string answer) "answered by scripted-model")))))

;; model.md §Providers: "`env:NAME` is read from the environment ... The layer resolves a
;; reference through a resolver the harness installs." The harness is the reader; the provider
;; receives a value.
(define env-document-path
  (string-append (or (getenv "TMPDIR") "/tmp") "/eutopia-boot-env.scm"))

(check-that "a credential reference is resolved from the environment"
  (lambda ()
    (setenv "EUTOPIA_TEST_KEY" "resolved-secret")
    (call-with-output-file env-document-path
      (lambda (port)
        (display "(ipsitas\n" port)
        (display "  (name \"env\") (role executor)\n" port)
        (display "  (components\n" port)
        (display "    (component (id session) (name eutopia-session) (version \"0.2.0\"))\n" port)
        (display "    (component (id agent) (name eutopia-agent) (version \"0.1.0\"))\n" port)
        (display "    (component (id loop) (name eutopia-agent-loop) (version \"0.2.0\"))\n" port)
        (display "    (component (id llm) (name eutopia-llm) (version \"0.3.1\")\n" port)
        (display "               (config ((format scripted)\n" port)
        (display "                        (model \"scripted-model\")\n" port)
        (display "                        (endpoint \"memory://\")\n" port)
        (display "                        (credential \"env:EUTOPIA_TEST_KEY\")\n" port)
        (display "                        (window 200000))))))\n" port)))
    (equal? ((boot env-document-path) "what is this")
            "answered by scripted-model with resolved-secret")))

;; registry.md §Which tools this step admits: a document names a tool row, and the row joins the
;; registry the document's tools component holds. This is the path that was missing: the loop
;; could only be given a surface the program built by hand.
(define *with-tools*
  (string-append
   "(ipsitas\n"
   "  (name \"tool\") (role executor)\n"
   "  (components\n"
   "    (component (id session) (name eutopia-session) (version \"0.2.0\"))\n"
   "    (component (id agent) (name eutopia-agent) (version \"0.1.0\"))\n"
   "    (component (id loop) (name eutopia-agent-loop) (version \"0.2.0\"))\n"
   "    (component (id llm) (name eutopia-llm) (version \"0.3.1\")\n"
   "      (config ((format tool-scripted)\n"
   "               (provider ((service . fake) (model . \"test\")\n"
   "                          (window 8000))))))\n"
   "    (component (id tools) (name eutopia-tools) (version \"0.1.2\"))\n"
   "    (component (id sandbox) (name eutopia-sandbox) (version \"0.2.0\"))\n"
   "    (component (id terminal) (name eutopia-tool-terminal) (version \"0.3.0\")\n"
   "      (inject tools sandbox))) \n"
   ")\n"))

;; registry.md §The call: the model asks for a tool, the registry dispatches, and what the tool
;; produced comes back in the conversation. The answer this format gives quotes the tool's own
;; output, so a conclusion that carries the marker can only exist if a real process ran.
(define (tool-answer-of messages)
  "The text a tool result in MESSAGES carries, or #f when no tool has answered yet."
  (let loop ((ms messages))
    (cond ((null? ms) #f)
          ((eq? (message-role (car ms)) 'tool)
           (let find ((blocks (message-content (car ms))))
             (cond ((null? blocks) #f)
                   ((eq? (block-kind (car blocks)) 'tool-result)
                    (let ((p (assq 'content (block-payload (car blocks)))))
                      (and p (cdr p))))
                   (else (find (cdr blocks))))))
          (else (loop (cdr ms))))))

(define *tool-format-rounds* 0)

(define (tool-scripted-format request)
  (set! *tool-format-rounds* (+ 1 *tool-format-rounds*))
  (let ((answered (tool-answer-of (or (assq-ref request 'messages) '()))))
    (when (and (not answered) (> *tool-format-rounds* 8))
      ;; A model that keeps asking because no answer arrives would spin forever. Saying so
      ;; makes the assertion fail with a reason instead of the suite hanging.
      (set! answered "<the tool never answered>"))
    (if answered
        (llm-message (list 'role 'assistant)
                     (list 'content
                           (list (text-block (string-append "tool said: " answered)))))
        (llm-message (list 'role 'assistant)
                     (list 'content
                           (list (tool-call-block
                                  (list 'id "call-1")
                                  (list 'name 'terminal)
                                  (list 'arguments
                                        (list (cons 'command "echo tool-marker"))))))))))

(llm-register-format! 'tool-scripted tool-scripted-format)

(check-that "one task runs a tool in a real process and answers with what it produced"
  (lambda ()
    (let* ((temp (string-append "/tmp/eutopia-realtool-"
                                (number->string (getpid))
                                "-" (number->string (random 1000000))))
           (path (string-append temp "/real-tool.scm")))
      (mkdir temp)
      (call-with-output-file path (lambda (port) (display *with-tools* port)))
      ;; `boot` answers with a procedure of one task; the task is what runs the tool.
      (let* ((run (boot path))
             (answer (run "run the tool and tell me what it said")))
        (and (string? answer)
             (string-contains answer "tool said: tool-marker")
             #t)))))

(check-that "a document that names a tool row puts it in the registry the tools component holds"
  (lambda ()
    (let* ((temp (string-append "/tmp/eutopia-tool-"
                                (number->string (getpid))
                                "-" (number->string (random 1000000))))
           (path (string-append temp "/with-tools.scm")))
      (mkdir temp)
      (call-with-output-file path (lambda (port) (display *with-tools* port)))
      (let* ((instance (assembly-load (list 'path path)))
             (root (assembly-instance-root instance))
             (tools (ctx-ref root 'eutopia-tools))
             (surface ((service-ref tools 'surface) 'all))
             (admitted ((cdr (assq 'admit surface)) #f #f)))
        (and (pair? admitted)
             (memq 'terminal (map (lambda (spec) (assq-ref spec 'name)) admitted))
             #t)))))

;; registry.md §Which tools this step admits: "What the model is shown is what it may call."
;; A schema the surface publishes is what `tool->wire` turns into the request, so the two
;; shapes have to be the same one. The mismatch this guards against: the surface emitted a
;; registry entry `(id name . spec)` shape (name = `(name . terminal)`) while `tool->wire`
;; read `(car tool)` as a symbol — neither the declaration nor the wire. A real request built
;; from a real surface is the only check that catches it, because a scripted provider never
;; goes through `tool->wire`.
(check-that "a real tools surface's schemas serialise into a chat-completion request"
  (lambda ()
    (let* ((temp (string-append "/tmp/eutopia-tools-wire-"
                                (number->string (getpid))
                                "-" (number->string (random 1000000))))
           (path (string-append temp "/with-tools.scm")))
      (mkdir temp)
      (call-with-output-file path (lambda (port) (display *with-tools* port)))
      (let* ((instance (assembly-load (list 'path path)))
             (root (assembly-instance-root instance))
             (tools (ctx-ref root 'eutopia-tools))
             (surface ((service-ref tools 'surface) 'all))
             (admitted ((cdr (assq 'admit surface)) #f #f))
             (schemas ((cdr (assq 'schemas surface)) admitted))
             (formats (resolve-module '(eutopia llm formats)))
             (build (module-ref formats 'chat-completion-request))
             (request (build (list (cons 'endpoint "https://e.invalid/v1")
                                   (cons 'model "m")
                                   (cons 'credential "k")
                                   (cons 'messages '())
                                   (cons 'tools schemas))))
             (body (cdr (assq 'body request)))
             (wire (module-ref formats 'to-json))
             (wire-body (wire body))
             (tools-out (cdr (assoc "tools" wire-body)))
             (first (and (vector? tools-out) (> (vector-length tools-out) 0)
                         (vector-ref tools-out 0)))
             (fn (and first (cdr (assoc "function" first)))))
        ;; Every schema's name is a symbol the surface publishes, and the wire carries it as
        ;; a string — not a pair, which is what the mismatch produced.
        (and (pair? schemas)
             (every (lambda (s) (symbol? (cdr (assq 'name s)))) schemas)
             (equal? (cdr (assoc "type" first)) "function")
             (string? (cdr (assoc "name" fn)))
             (string? (cdr (assoc "description" fn)))
             #t)))))

;; telemetry.md §Composition: "`telemetry` is named in the composition alongside what it
;; observes". A deployment that carries it records a turn; a record nobody emits is not a
;; component that was delivered. This drives the product's own session source and reads what
;; arrived at a sink — the shape the component publishes, through the wiring the program does.
(check-that "a turn is recorded by the deployment's telemetry, through the product's own path"
  (lambda ()
    (let* ((temp (string-append "/tmp/eutopia-tel-"
                                (number->string (getpid))
                                "-" (number->string (random 1000000))))
           (path (string-append temp "/tel.scm")))
      (mkdir temp)
      (call-with-output-file path
        (lambda (port)
          (display "(ipsitas\n" port)
          (display "  (name \"tel\") (role executor)\n" port)
          (display "  (components\n" port)
          (display "    (component (id session) (name eutopia-session) (version \"0.2.0\"))\n" port)
          (display "    (component (id agent) (name eutopia-agent) (version \"0.1.0\"))\n" port)
          (display "    (component (id loop) (name eutopia-agent-loop) (version \"0.2.0\"))\n" port)
          (display "    (component (id llm) (name eutopia-llm) (version \"0.3.1\")\n" port)
          (display "               (config ((format scripted) (model \"scripted-model\")\n" port)
          (display "                        (endpoint \"memory://\") (window 200000))))\n" port)
          ;; The component the record goes to: named in the composition alongside what it
          ;; observes (telemetry.md §Composition).
          (display "    (component (id telemetry) (name eutopia-telemetry) (version \"0.1.1\"))))\n" port)))
      ;; The sink is the deployment's own: what arrived is a telemetry record, and the
      ;; component publishes the sink register for exactly this.
      (let* ((instance (assembly-load (list 'path path)))
             (root (assembly-instance-root instance))
             (tel (ctx-ref root 'eutopia-telemetry))
             (seen '()))
        ((service-ref tel 'sink) (lambda (r) (set! seen (cons r seen))))
        (let* ((sessions (boot-sessions path))
               (sop (lambda (k) (cdr (assq k sessions))))
               (s ((sop 'open))))
          ((sop 'prompt) s "hello")
          ;; the record is the turn's: named `turn`, carrying the session and its state
          (and (= (length seen) 1)
               (let ((record (car seen)))
                 (and (eq? (cadr (assq 'name (cdr record))) 'turn)
                      (let ((fields (cadr (assq 'fields (cdr record)))))
                        (equal? (cdr (assq 'state fields)) 'concluded))))))))))

;; protocol.md §Fork and rewind: `at` names the entry the caller acts from and may name any
;; entry; naming one the record does not hold is refused rather than answered with a copy of
;; everything. `text` is optional: a rewind with none appends nothing.
(check-that "a fork names a real entry, a rewind with no text appends nothing"
  (lambda ()
    (let* ((temp (string-append "/tmp/eutopia-fork-"
                                (number->string (getpid))
                                "-" (number->string (random 1000000))))
           (path (string-append temp "/fork.scm")))
      (mkdir temp)
      (call-with-output-file path
        (lambda (port)
          (display "(ipsitas\n" port)
          (display "  (name \"fork\") (role executor)\n" port)
          (display "  (components\n" port)
          (display "    (component (id session) (name eutopia-session) (version \"0.2.0\"))\n" port)
          (display "    (component (id agent) (name eutopia-agent) (version \"0.1.0\"))\n" port)
          (display "    (component (id loop) (name eutopia-agent-loop) (version \"0.2.0\"))\n" port)
          (display "    (component (id llm) (name eutopia-llm) (version \"0.3.1\")\n" port)
          (display "               (config ((format scripted) (model \"m\")\n" port)
          (display "                        (endpoint \"memory://\") (window 200000))))))\n" port)))
      (llm-register-format! 'scripted
                            (lambda (request)
                              (llm-message (list 'role 'assistant)
                                           (list 'content (list (text-block "answered"))))))
      (let* ((sessions (boot-sessions path))
             (op (lambda (k) (cdr (assq k sessions))))
             (s ((op 'open))))
        ((op 'prompt) s "first")
        ((op 'prompt) s "second")
        (let* ((page ((op 'history) s #f 100 'oldest))
               (items (vector->list (cdr (assq 'items page))))
               (n (length items))
               (at (cdr (assq 'message-id (list-ref items (- n 2)))))
               (branched ((op 'fork) s at))
               (b ((op 'resume) branched))
               (bp ((op 'history) b #f 100 'oldest))
               (bitems (vector->list (cdr (assq 'items bp))))
               (rewound ((op 'rewind) s at #f))
               (a ((op 'resume) rewound))
               (rp ((op 'history) a #f 100 'oldest))
               (ritems (vector->list (cdr (assq 'items rp)))))
          (and (= n 6)
               ;; acting from the second user input keeps the first turn and drops the rest
               (< (length bitems) n)
               ;; a rewind with no text appends nothing: the branch is shorter, not shorter
               ;; plus an empty message the model would answer
               (< (length ritems) n)
               ;; naming an entry the record does not hold is refused
               (catch #t
                 (lambda ()
                   ((op 'fork) s "no-such-entry")
                   #f)
                 (lambda (key . args) (eq? key 'no-such-entry)))))))))

(format #t "~%passed: ~a  failed: ~a~%" passed failed)
(exit (if (zero? failed) 0 1))
