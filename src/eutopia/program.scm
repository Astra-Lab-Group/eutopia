;;; The program's entry.
;;;
;;; program.md §The program is not a component: "A component is loaded by an instance document;
;;; the program loads the document." Nothing reaches this module through a service key, and no
;;; document names it — it is what reads the document, so it cannot be one of the things the
;;; document declares.
;;;
;;; It does four things and adds no fifth: read and assemble, take the services the document
;;; provided, wire them, answer one task.

(define-module (eutopia program)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-13)
  #:use-module (ice-9 format)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (eutopia assembly)
  #:use-module (eutopia composition)
  #:use-module (eutopia agent)
  #:use-module (eutopia agent-loop)
  #:use-module (eutopia session)
  #:use-module (eutopia history-projection)
  #:use-module (eutopia session-persistence)
  #:use-module (eutopia loader)
  #:use-module (eutopia config-manager)
  #:use-module (eutopia home)
  #:export (boot boot-sessions boot-serve)
  #:re-export (current-event-sink))

;; ---------------------------------------------------------------------------
;; Reading the services a document provided
;; ---------------------------------------------------------------------------

;; A service is reached by the key the component published. `boot` asks for the four it needs
;; and reports a missing one as the document's fault rather than as its own: the document did
;; not name that component, and a program that substituted a default would be configuring the
;; deployment from a second place.
(define (service root key)
  (let ((s (catch #t
             (lambda () (ctx-ref root key))
             (lambda (k . a) #f))))
    (unless s
      (throw 'program-no-service key))
    s))

(define (operation root key op)
  (service-ref (service root key) op))

;; ---------------------------------------------------------------------------
;; The program
;; ---------------------------------------------------------------------------

;; model.md §Providers: the harness reads its own credentials. This is the only place either
;; store is read; the model layer holds this procedure and nothing else, which is what lets a
;; provider added while the harness runs resolve through the same path.
(define (harness-resolver root)
  (lambda (reference)
    (cond
     ((string-prefix? "env:" reference)
      (let ((name (substring reference 4)))
        (or (getenv name)
            (throw 'program-no-credential reference))))
     ((string-prefix? "keyring:" reference)
      ;; The keyring is reached by service key, not by import: the harness's credentials are
      ;; read by the harness, and the component that holds them lives in its own package.
      (let ((service (catch #t
                       (lambda () (ctx-ref root 'eutopia-keyring))
                       (lambda (key . args) #f))))
        (unless service
          (throw 'program-no-keyring reference))
        (let ((answer ((service-ref service 'resolve) (substring reference 8))))
          (unless answer
            (throw 'program-no-credential reference))
          ;; The keyring answers with the value and its revision; the format wants the value.
          (if (pair? answer) (car answer) answer))))
     (else reference))))

;; ---------------------------------------------------------------------------
;; What the prompt and the turn carry
;; ---------------------------------------------------------------------------
;;;
;;; agent.md: "The two text contributors contribute; the assembler assembles." A contributor
;;; hands over text; this puts it where it belongs. Norma's part that does not change with the
;;; declaration goes into the prompt, and the part that does goes into the turn: a prompt
;;; cache matches a prefix that runs through every earlier message, so text that changes
;;; mid-session must sit after them.

(define (scopes-of norma agent-entry)
  "The scopes the session declared, or an empty list when it declared none. `get-scopes`
answers `#f` for a record that carries no declaration, which is a deployment that declared
nothing rather than an error; a failure to read the record is not caught here, because a
declaration that cannot be read is not the same as one that was never made."
  (let ((record (agent-value agent-entry 'session)))
    (or ((service-ref norma 'scopes) (record-id-of record)) '())))


;; skills.md: "The catalogue carries the name and a summary, not the body: a prompt that showed
;; every body would spend the context on skills the task does not use." So the prompt shows what
;; can be loaded, and the tool brings one body in when the task needs it.
(define (skills-section-text skills)
  (let ((entries ((service-ref skills 'catalogue))))
    (and (pair? entries)
         (string-append
          "## Skills\n\n"
          "A skill is a body of guidance this deployment provides. It is not in this prompt; the\n"
          "`skill` tool brings one in by name when the task needs it.\n\n"
          (apply string-append
                 (map (lambda (entry)
                        (format #f "- ~a: ~a\n"
                                (cdr (assq 'name entry))
                                (cdr (assq 'summary entry))))
                      entries))))))

(define (assembling-prompt prompt norma skills persona)
  "The prompt a turn reads: the deployment's persona first, then whatever contributes text.

   instance.md §name, role and persona: `persona` is \"the text that states who this
   deployment is, for its prompt\". It is the document's own field, so the program reads it
   and contributes it here rather than a component inventing a second source; a deployment
   that writes none has no such section and the prompt is what the rest contributes."
  (lambda (agent-entry task)
    (when (and persona (not (string-null? persona)))
      ((service-ref prompt 'section)
       (list 'name 'persona)
       (list 'position 10)
       (list 'text persona)))
    (let ((catalogue (and skills (skills-section-text skills))))
      (when catalogue
        ((service-ref prompt 'section)
         (list 'name 'skills)
         (list 'position 90)
         (list 'text catalogue))))
    (when norma
      (for-each (lambda (section)
                  ((service-ref prompt 'section)
                   (list 'name (car section))
                   (list 'position (cadr section))
                   (list 'text (caddr section))))
                ((service-ref norma 'sections) (scopes-of norma agent-entry))))
    ((service-ref prompt 'assemble))))

(define (turn-text-of norma)
  (lambda (agent-entry task)
    ((service-ref norma 'turn) (scopes-of norma agent-entry))))

;;; agent.md §Compaction: "The loop decides when to compact and which range to replace. It
;;; reads the meter, applies Session's retention rule, and hands `eutopia-compaction` the
;;; range it has already chosen." The two are separate components, each read by the key it
;;; publishes: the loop is handed the surface the loop expects, not the two modules.
;;;
;;; Neither key is required. A document that loaded no meter compacts on the overflow path
;;; alone, and one that loaded neither never compacts — an instance with no compaction is a
;;; deployment that chose not to, not a broken one.
(define (compaction-surface root)
  (let ((meter (catch #t
                 (lambda () (ctx-ref root 'eutopia-token-meter))
                 (lambda (key . args) #f)))
        (compactor (catch #t
                     (lambda () (ctx-ref root 'eutopia-compaction))
                     (lambda (key . args) #f))))
    (and meter compactor
         (compaction-of
          (lambda (record window)
            ((service-ref meter 'pressure) record #:window window))
          (lambda (record range trigger target)
            ((service-ref compactor 'compact!) record range
                                                 #:trigger trigger #:target target))))))

;; ---------------------------------------------------------------------------
;; The instance's name, and the directory its data lives in
;; ---------------------------------------------------------------------------
;;
;; instance.md §name, role and persona: `name` is required. A document that does not write
;; one is still given a name here, so a deployment someone downloaded starts: "default",
;; and when that directory already belongs to someone else, "default-1", "default-2" — and
;; the name is written back to the document so the deployment keeps it.

(define (document-instance-name doc)
  "The `name` the document declares, or #f.
   DOC is a normalised document: `((name \"x\") (role y) ...)`."
  (let ((n (assq 'name doc)))
    (and n (cadr n))))

(define (instance-name-of path)
  "The name the document at PATH declares, or #f when it declares none (or is unreadable)."
  (let ((doc (catch #t (lambda () (loader-read (list 'path path)))
                    (lambda (k . a) #f))))
    (and doc (document-instance-name doc))))

(define (dir-exists? p)
  (catch #t (lambda () (stat p) #t) (lambda (k . a) #f)))

(define (default-name-choice)
  "The first name no deployment has taken yet: default, default-1, default-2, ...
   The directory is the ledger — a deployment whose home directory exists has the name."
  (let loop ((n 0))
    (let ((name (if (= n 0) "default" (string-append "default-" (number->string n)))))
      (if (dir-exists? (eutopia-home name))
          (loop (+ n 1))
          name))))

(define (write-name-back path name)
  "Write (name NAME) into the document at PATH, keeping what else it says."
  (let* ((doc (loader-read (list 'path path)))
         (kept (remove (lambda (x) (and (pair? x) (eq? (car x) 'name))) doc)))
    (config-manager-write (cons 'ipsitas (cons (list 'name name) kept))
                          (list 'path path))))

(define (resolved-instance-name path)
  "The deployment's name: what the document declares, or the default this deployment takes
   (and keeps, written back into the document)."
  (let ((name (instance-name-of path)))
    (if name
        name
        (let ((chosen (default-name-choice)))
          (catch #t (lambda () (write-name-back path chosen))
                    (lambda (k . a) #f))
          chosen))))

(define (booted path)
  "Assemble PATH and wire its services. Answers (root loop registry records configured).

   Shared by `boot` (one task) and `boot-sessions` (many sessions): both do the same four
   things up to wiring, and differ only in what they hand the caller."
  (let* ((instance (assembly-load (list 'path path)))
         (root (assembly-instance-root instance))
         (llm (service root 'eutopia-llm))
         (loop (service root 'eutopia-agent-loop))
         (registry (service root 'eutopia-agent))
         (records (service root 'eutopia-session)))
    ;; model.md §Providers: the resolver belongs to the layer, so a provider configured later
    ;; resolves through it too.
    ((service-ref llm 'resolver!) (harness-resolver root))
    ;; program.md: "the model service's call becomes the loop's provider". The window travels
    ;; with it, because the loop hands it to the model layer and reads it back from there.
    ;; registry.md §Which tools this step admits: "A registry publishes the surface the loop
    ;; wants." A deployment that loaded no tools surface configures none, and the loop runs
    ;; without tools — which is a deployment with no tools, not an error.
    (let ((tools (catch #t
                   (lambda () (ctx-ref root 'eutopia-tools))
                   (lambda (key . args) #f)))
          (prompt (catch #t
                    (lambda () (ctx-ref root 'eutopia-system-prompt))
                    (lambda (key . args) #f)))
          (norma (catch #t
                   (lambda () (ctx-ref root 'eutopia-norma))
                   (lambda (key . args) #f)))
          (skills (catch #t
                    (lambda () (ctx-ref root 'eutopia-skill))
                    (lambda (key . args) #f)))
          ;; instruction.md: `persona` is a field of the document (name, role and persona
          ;; in instance.md §Top-level structure). It is read beside the assembled services
          ;; because it is the deployment's own statement, not a component's service.
          (persona (catch #t
                     (lambda ()
                       (let ((d (document-value (loader-read (list 'path path)) 'persona)))
                         (and d (cadr d))))
                     (lambda (key . args) #f))))
      ((service-ref loop 'configure!)
       (list 'provider ((service-ref llm 'provider)))
       (list 'window ((service-ref llm 'window)))
       (list 'tools (and tools ((service-ref tools 'surface) 'all)))
       (list 'prompt (and prompt (assembling-prompt prompt norma skills persona)))
       (list 'turn (and norma (turn-text-of norma)))
       (list 'compaction (compaction-surface root))))
    ;; The wired program, as a value: the loop's services, the wired loop, and the context —
    ;; what a caller that opens sessions (rather than answers one task) needs.
    ;;
    ;; The sessions source is provided on the root context as well, so a component whose
    ;; effect body is a client of sessions (the protocol host) can read it by key without
    ;; importing this module. program.md: a later release may hold a long-running harness
    ;; behind a protocol surface; this is that surface's session source.
    (let* ((agent-name (resolved-instance-name path))
           (home (eutopia-home agent-name))
           (sessions (make-session-source loop registry records (eutopia-state-dir agent-name) llm path root)))
      (ctx-provide root 'sessions sessions)
      ;; The answerer a component that asks a human (approval, ask-user) uses: the protocol
      ;; host's `host-answerer`, over whichever surface the document assembled. A deployment
      ;; that assembles no protocol surface has no answerer, and a question fails closed.
      (let* ((host-svc (catch #t (lambda () (ctx-ref root 'eutopia-protocol-host))
                             (lambda (k . a) #f)))
             (host (and host-svc (let ((p (assq 'host (cdr host-svc)))) (and p (cdr p)))))
             ;; the document's serve clause names the surface: a `(serve web)` deployment
             ;; serves protocol-direct (interface.md §The process model: the interface
             ;; server is its client, a separate process). The core bundle also carries
             ;; protocol-acp, so a plain `find` over all three would pick the wrong one.
             (declared (catch #t (lambda () (composition-servers-of (loader-read (list 'path path))))
                              (lambda (k . a) '())))
             (surface (case (and (pair? declared) (car declared))
                        ((web) 'eutopia-protocol-direct)
                        ((acp) 'eutopia-protocol-acp)
                        ((direct) 'eutopia-protocol-direct)
                        (else (find (lambda (key) (ctx-ref/unchecked root key #f))
                                    '(eutopia-protocol-acp eutopia-protocol-direct))))))
        (when (and host surface)
          (let* ((svc (ctx-ref root surface))
                 (write! (let ((p (assq 'write-request (cdr svc)))) (and p (cdr p)))))
            (when write!
              (ctx-provide root 'eutopia-answerer
                           ( (module-ref (resolve-module '(eutopia protocol-host)) 'host-answerer)
                             host #f write!))))))
      ;; The deployment's home, so a component that keeps its own durable state (the protocol
      ;; host's mapping) places it under the one directory the deployment owns.
      (ctx-provide root 'eutopia-home home)
      ;; The document this deployment runs with, so a reader that needs it as it stands
      ;; asks the config manager (assembly.md §Editing a document) instead of opening it.
      (ctx-provide root 'eutopia-document-path path)
      (list 'program (cons 'root root) (cons 'loop loop)
            (cons 'registry registry) (cons 'records records)
            (cons 'sessions sessions)
            (cons 'name agent-name)))))

;; The loop's conclusion is a tagged value and the program's answer is not: `(concluded "x")`
;; reaches the caller as `"x"`, and a failure reaches it as the kind the layer named.
(define (unpack outcome)
  (cond ((not (pair? outcome)) outcome)
        ((eq? (car outcome) 'concluded) (cadr outcome))
        ((eq? (car outcome) 'failed) outcome)
        (else outcome)))

;; telemetry.md: "Telemetry observes. It does not decide, does not retry, and does not change
;; what an instance does." A turn's outcome is known here, in the wiring layer, so this is
;; where a record of it is handed to the deployment's telemetry — reached by service key, so
;; this module never depends on the extension layer. A deployment that carries no telemetry
;; component records nothing: the service is absent rather than defaulted, and a sink that
;; fails cannot change what the turn did.
(define (observe-turn! root session-id outcome)
  (let ((svc (and root (catch #t (lambda () (ctx-ref root 'eutopia-telemetry))
                              (lambda (k . a) #f)))))
    (when (and svc (pair? svc) (eq? (car svc) 'service))
      (let* ((state (cond ((not (pair? outcome)) outcome)
                          ((eq? (car outcome) 'failed) 'failed)
                          (else 'concluded)))
             (record ((service-ref svc 'event)
                      (list 'name 'turn)
                      (list 'fields (list (cons 'session (session-id-text session-id))
                                          (cons 'state state)))
                      (list 'at (current-time)))))
        (catch #t
          (lambda () ((service-ref svc 'observe!) record))
          (lambda (k . a) #f))))))

(define (program-field program key)
  (let ((p (assq key (cdr program)))) (and p (cdr p))))

(define (boot path)
  "PATH becomes a procedure of one task. The procedure answers with the loop's conclusion.

   Assembling is `assembly-load`'s work and the kernel's; wiring is this module's only
   contribution. The model layer publishes a call and knows nothing of a loop; the loop needs a
   call and knows nothing of a provider. This is where those two become one running harness.

   A document that cannot produce a running harness fails here, before any task starts, so a
   deployment learns its document is wrong rather than watching a run produce nothing."
  (let* ((program (booted path))
         (loop (program-field program 'loop))
         (registry (program-field program 'registry))
         (records (program-field program 'records)))
    (lambda (task-text)
      ;; program.md: "Answer one task — start the loop, drive it to its conclusion, return the
      ;; answer." The record is opened per task: the shell holds no state between runs, so a
      ;; second task is a new record rather than a continuation.
      (let* ((record (apply (service-ref records 'open) (list (list 'id task-text))))
             (created (apply (service-ref registry 'create)
                             (list (list 'session record)
                                   (list 'config (list (list 'id 'agent)))))))
        (unless (eq? (car created) 'created)
          (throw 'program-no-agent (cadr created)))
        (let ((entry (agent-handle-agent (cadr created))))
          ;; `run` is variadic and its field reader takes `(key value)`: the fields are spread,
          ;; not passed as one list.
          (let ((outcome (apply (service-ref loop 'run) entry
                                (list (list 'task task-text)))))
            (unpack outcome)))))))

;; ---------------------------------------------------------------------------
;; Sessions: more than one task over one assembled program
;; ---------------------------------------------------------------------------
;;
;; "A later release may hold a long-running harness behind a protocol surface" (program.md).
;; This is that entry: an assembled program that opens SESSIONS, each one an agent over a
;; record that outlives a prompt. A session answers as many prompts as it is given — each
;; prompt joins the same record, so the conversation continues rather than restarting.
;;
;; A session is a value:
;;   (session (record . r) (agent . entry) (handle . h))
;; and the entry to this module returns (open prompt live? close).

(define (session-id-text id)
  "The session id as the text a file name is made of: a string as it is, a number its digits, a symbol its name."
  (cond ((string? id) id) ((number? id) (number->string id)) ((symbol? id) (symbol->string id)) (else (format #f "~a" id))))

(define (session-field s key)
  "KEY's value in session S."
  (let ((p (and (pair? s) (eq? (car s) 'session) (assq key (cdr s)))))
    (and p (cdr p))))

(define *session-clone-counter* 0)

(define (fresh-session-id)
  "A fresh session identifier: the UTC date, an underscore, sixteen hex digits - the shape
   protocol.md §Transport gives an id (the wire's id-valid? refuses anything else)."
  (let* ((day (strftime "%Y%m%d" (gmtime (current-time))))
         (hex "0123456789abcdef"))
    (string->symbol
     (let loop ((n 16) (acc '()))
       (if (zero? n)
           (string-append day "_" (list->string acc))
           (loop (- n 1) (cons (string-ref hex (random 16)) acc)))))))

(define (clone-session-into records registry store! session at text)
  "protocol.md §Fork and rewind: a new session whose record keeps every entry before AT (the
entry id the caller acts from, which may name any entry of the record). TEXT non-#f appends it
as the new user input (a rewind); #f appends nothing (a fork). The source record is untouched.

AT must name an entry the record holds: a caller that names one it does not would otherwise
receive a copy of the whole session, which is a branch nobody asked for."
  (let* ((record (session-field session 'record))
         (entries ((service-ref records 'entries) record))
         (before (let loop ((xs entries) (out '()))
                   (cond ((null? xs) #f)
                         ((string=? (entry-id-of (car xs)) at) (reverse out))
                         (else (loop (cdr xs) (cons (car xs) out))))))
         (fresh ((service-ref records 'open) (list 'id "session"))))
    ;; `before` is #f exactly when the scan ran off the end: AT named nothing the record
    ;; holds, so there is no branch to take rather than a copy of everything.
    (unless before
      (throw 'no-such-entry
             (format #f "fork: ~a is not an entry of this session" at)))
    (for-each (lambda (e) ((service-ref records 'append) fresh e)) before)
    ;; protocol.md §Fork and rewind: `text` is optional and an absent or blank one means
    ;; nothing is appended. A blank line is not an input, so a caller that wanted no new
    ;; input says so by sending none — rather than leaving the record a trailing empty
    ;; message the model would answer.
    (when (and (string? text) (not (string=? text "")))
      ((service-ref records 'append) fresh
       (session-entry (kind 'task) (content text) (producer 'user))))
    (let* ((id (fresh-session-id))
           (created (apply (service-ref registry 'create)
                           (list (list 'session fresh)
                                 (list 'config (list (list 'id id)))))))
      (store! (list 'session (cons 'id id) (cons 'record fresh)
                    (cons 'entry (agent-handle-agent (cadr created)))
                    (cons 'live #t)))
      id)))

(define (credential-field? key)
  "Whether KEY names a credential: a value under it is described, never disclosed."
  (and (memq key '(credential secret token password api-key api_key auth-key)) #t))

;; Harness admission is never a deployment setting, even for wheel.
(define (settings-component? entry)
  (and (pair? entry) (eq? (car entry) 'component)
       (let ((id (assq 'id (cdr entry))))
         (and id (not (member (cadr id) '(access "access")))))))

(define (name-text x)
  "A component id or field name as text: a symbol's name, a string itself."
  (if (symbol? x) (symbol->string x) x))

(define (component-schema module-name)
  "The configuration schema MODULE-NAME declares through `component-config`, or #f.

   A component's fields mean what the component says they mean (configuration.md: what a
   component's configuration fields are is the component's own contract). A component that
   declares nothing answers nothing, and the surface falls back to a plain text field."
  (and module-name
       (catch #t
         (lambda ()
           (let* ((iface (resolve-interface module-name))
                  (v (module-variable iface 'component-config)))
             (and v (variable-bound? v)
                  (let ((schema ((variable-ref v))))
                    (and (list? schema) (pair? schema) schema)))))
         (lambda (k . a) #f))))

(define (schema-for doc id)
  "The schema of the component ID in DOC, resolved through the document's own rows.

   The rows are what composition makes of the document: a patch row names an id, and the
   composed row for that id names the module the id's component is. A document that cannot
   compose (it is being edited) answers no schema rather than failing the describe."
  ;; The document the config manager read still carries its `eutopia` head; composition
  ;; reads the document value `loader-read` answers, which is the same list without it
  ;; (loader.scm §loader-normalise). Composing the raw form is an error, and a describe
  ;; that failed on it would answer no schema for every component.
  (let* ((normalised (if (and (pair? doc) (eq? (car doc) 'ipsitas)) (cdr doc) doc))
         (rows (catch #t (lambda () (composition-compose normalised)) (lambda (k . a) '())))
         (want (name-text id))
         (row (find (lambda (r) (equal? (name-text (composition-row-id r)) want)) rows)))
    (and row (component-schema (composition-row-module row)))))

(define (schema-entry schema field)
  "FIELD's entry in SCHEMA: its attributes as an alist, or #f when it declared none.

   A schema is a list of `(field ((attribute value) ...))` entries — a field's name and the
   attributes the component states for it (`type`, and `choices` where it is a choice)."
  (let* ((spec (and (list? schema) (assq field schema)))
         (body (and spec
                    (cond ((and (pair? (cdr spec)) (null? (cddr spec))) (cadr spec))
                          ((pair? (cdr spec)) (cdr spec))
                          (else #f)))))
    (and (list? body) (pair? body) body)))

(define (schema-type schema field)
  "The declared kind of FIELD in SCHEMA, or #f when the component declared none."
  (let ((t (and (schema-entry schema field) (assq 'type (schema-entry schema field)))))
    (and t (cadr t))))

(define (schema-choices schema field)
  "The values FIELD admits, when SCHEMA declares it a choice; otherwise #f."
  (let ((c (and (schema-entry schema field) (assq 'choices (schema-entry schema field)))))
    (and c (cadr c))))

(define (config-value-of-type type value field)
  "VALUE as the kind TYPE says FIELD holds (configuration.md: a field's kind is the
   component's own declaration).

   The wire carries every scalar as text (protocol.md §Transport), so a number, a boolean
   and a name all arrive as strings: writing them back unread would turn a number into its
   digits and a name into a string the component no longer recognises. A value the kind
   does not admit is refused here, before the document is written."
  (case type
    ((number)
     (cond ((number? value) value)
           ((string? value) (or (string->number value)
                                (error "config/set: a number is required" field value)))
           (else (error "config/set: a number is required" field value))))
    ((boolean)
     (cond ((boolean? value) value)
           ((string? value)
            (cond ((member value '("true" "yes" "on" "1")) #t)
                  ((member value '("false" "no" "off" "0")) #f)
                  (else (error "config/set: true or false is required" field value))))
           (else (error "config/set: true or false is required" field value))))
    ((select)
     ;; A name the document writes unquoted: `(format browser-script)`, not a string.
     (let ((text (if (symbol? value) (symbol->string value) value)))
       (if (string? text)
           (string->symbol text)
           (error "config/set: a name is required" field value))))
    ((list)
     (let ((items (cond ((list? value) value)
                        ((vector? value) (vector->list value))
                        ((string? value) (if (string-null? value) '() (list value)))
                        (else (error "config/set: a list is required" field value)))))
       (map (lambda (v) (if (string? v) (string->symbol v) v)) items)))
    ((credential text)
     (if (string? value) value (format #f "~a" value)))
    (else value)))

(define (describe-config fields)
  "FIELDS as the surface may show them: a credential's presence, not its value.

   A field whose value is a list (the `models` entry: a list of model objects) is a vector
   here, so the wire writes repeated <item> elements: a one-element list of objects is
   read as one alist object by wire's alist test (protocol-direct.scm), and the surface
   then gets an object instead of an array."
  (map (lambda (f)
         (if (and (pair? f) (pair? (cdr f)))
             ;; A field is a two-element list, never a dotted pair: `cons` with a vector
             ;; cdr makes `(ask-for . #(run-command))`, which the wire's dotted-pair branch
             ;; passes to wire-value, and wire-value has no vector case — so the vector is
             ;; written as the text `#(run-command)` instead of one <item> per element. A
             ;; proper list reaches the alist branch and the vector is written as items.
             (list (car f)
                   (cond ((credential-field? (car f)) (if (cadr f) 'set 'unset))
                         ((list? (cadr f)) (list->vector (cadr f)))
                         ((vector? (cadr f)) (cadr f))
                         (else (cadr f))))
             f))
       (or fields '())))

(define (set-config-field config field value)
  "CONFIG with FIELD set to VALUE; the rest of the entries stay as they were.

   CONFIG is the document's config: a list of fields, each a two-element list `(key value)`
   (instance.md: the config is a list of fields). The field's entry keeps that shape."
  (cond
   ((null? config) (list (list field value)))
   ((and (pair? (car config)) (= (length (car config)) 2) (eq? (car (car config)) field))
    (cons (list field value) (cdr config)))
   (else (cons (car config) (set-config-field (cdr config) field value)))))

;; The serving thread passes this binding to its prompt workers. No global
;; writer shared by deployments. The model stream ends once per model call;
;; the direct turn ends once, after all tool rounds.
(define current-direct-notifier (make-parameter #f))

(define (with-turn-stream session thunk)
  (let ((factory (current-direct-notifier)))
    (if (not factory)
        (thunk)
        (let ((send (factory (session-id-text (session-field session 'id))))
              (streamed? #f))
          (define (model-event event)
            (let ((kind (if (and (list? event) (every pair? event))
                            (assq-ref event 'event) (car event))))
              (when (eq? kind 'text)
                (set! streamed? #t)
                (send event))))
          (define (observe entry)
            (let* ((update (entry->update 0 entry))
                   ;; an entry the surface does not carry has no update: no kind, and the
                   ;; livestream passes it over exactly as the page does
                   (kind (and update (assq-ref update 'kind)))
                   (reply? (eq? (entry-kind-of entry) 'reply)))
              (when kind
                (unless (or (equal? kind "done")
                            (and reply? (or streamed? (equal? (assq-ref update 'text) ""))))
                  (send (cons (string->symbol kind)
                              (remove (lambda (f) (memq (car f) '(seq kind))) update)))))
              (when reply? (set! streamed? #f))))
          (let* ((outcome (parameterize ((current-event-sink model-event)
                                         (current-entry-sink observe)) (thunk)))
                 (state (if (pair? outcome) (car outcome) outcome)))
            (send (list 'done (cons 'state (if (memq state '(concluded cancelled)) state 'failed))))
            outcome)))))

(define (make-session-source loop registry records state-dir llm path root)
  "The session source: (open), (prompt session text), (live? session), (close session).

   Each session opens a record and an agent over it. A prompt runs a turn on that agent
   against the record it already has, so a second prompt continues the same conversation.

   STATE-DIR is the directory records are written to (`<home>/sessions`): an open session is
   stored there, and every prompt stores it again — the record is the transcript, so a
   session that outlives the process is one a later process can load. LLM is the model layer
   the record's turns are measured against, PATH the deployment document, and ROOT the context
   the deployment's components are provided on: a source that reads one of them (the token
   meter, for instance) reads it from here rather than by fishing an argument list."
  (define (ensure-dir! d)
    "Make D and its parents."
    (let loop ((d d))
      (when (and d (not (string-null? d)) (not (file-exists? d)))
        (loop (dirname d))
        (catch #t (lambda () (mkdir d #o700)) (lambda (k . a) #f)))))

  (define doc-path path)
  ;; assembly.md §Editing a document: the manager is the one place the document is read or
  ;; written. The service is asked for the document by name; a deployment that loaded no
  ;; config manager falls back to the module function on the path the program was given.
  (define manager (and root
                       (catch #t (lambda () (ctx-ref root 'eutopia-config-manager))
                         (lambda (k . a) #f))))
  (define (document-read)
    (if manager
        ((service-ref manager 'read))
        (config-manager-read (list 'path doc-path))))
  (define (document-write doc)
    (if manager
        ((service-ref manager 'write) doc)
        (config-manager-write doc (list 'path doc-path))))

  (define (store! session)
    (let ((record (session-field session 'record))
          (id (session-field session 'id)))
      (catch #t
        (lambda ()
          (ensure-dir! state-dir)
          ;; the session id is the protocol's id shape (<YYYYMMDD>_<16 hex>) or a number,
          ;; whichever the backend minted: its text is the file's name.
          (session-store record (list 'path (string-append state-dir "/" (session-id-text id) ".scm"))))
        (lambda (k . a) #f))
      session))
  (let ((n 0))
    (list
   (cons 'open
         ;; OPEN may be handed the identifier the caller will address the session by: the
         ;; protocol host allocates one (a fresh id) and passes it, so the record on disk
         ;; is named by the id a later process will look up (resume: <id>.scm). A caller
         ;; that passes nothing gets the source's own counter, which only survives while
         ;; the process does.
         (lambda args
           (set! n (+ n 1))
           (let* ((given (and (pair? args) (car args)))
                  (id (or given n))
                  (record (apply (service-ref records 'open) (list (list 'id "session"))))
                  (created (apply (service-ref registry 'create)
                                  (list (list 'session record)
                                        (list 'config (list (list 'id id)))))))
             (unless (eq? (car created) 'created)
               (throw 'program-no-agent (cadr created)))
             (store! (list 'session (cons 'id id) (cons 'record record)
                           (cons 'entry (agent-handle-agent (cadr created)))
                           (cons 'live #t))))))
   (cons 'prompt
         ;; input-modes.md: a prompt with no mode is the ordinary way to send a message — it
         ;; starts a turn of its own. Every mode presupposes a turn (§Whether a turn is
         ;; running decides what is available), so an explicit mode always goes to the loop's
         ;; inbox rather than to `run`: `queue` waits there for the turn that is running and
         ;; becomes its next turn, `steer` is taken at the running turn's next step, and
         ;; `interrupt` stops the run and carries its message as the one that follows. Running
         ;; a turn for an explicit `queue` would be a second turn on one session, which the
         ;; claim refuses and the record cannot hold.
         (lambda (session text . rest)
           (let* ((given (and (pair? rest) (pair? (car rest)) (car rest)))
                  (mode (let ((m (and given (assq 'mode given)))) (and m (cdr m))))
                  ;; protocol.md §Models: the session's model choice travels with the turn
                  ;; so the loop calls the model the session selected. A prompt with no
                  ;; choice leaves the deployment's configured model in force.
                  (model-choice (let ((m (and given (assq 'model given)))) (and m (cdr m))))
                  (reasoning-choice (let ((r (and given (assq 'reasoning given)))) (and r (cdr r))))
                  (attachments (let ((a (and given (assq 'attachments given))))
                                 (and a (cdr a))))
                  ;; Keep the user text as the task's visible text, while carrying
                  ;; immutable attachment references in the same record entry.
                  (task (if attachments
                            (list (cons 'text text) (cons 'attachments attachments))
                            text))
                  (entry (session-field session 'entry)))
             (and entry
                  (if mode
                      (begin
                        ((service-ref loop 'submit!) entry mode text)
                        (store! session)
                        (if (eq? mode 'interrupt) 'done 'accepted))
                      (let ((outcome
                             (with-turn-stream session
                               (lambda ()
                                 (apply (service-ref loop 'run) entry
                                      (append
                                       (list (list 'task task))
                                       (if model-choice (list (list 'model model-choice)) '())
                                       (if reasoning-choice
                                           (list (list 'reasoning reasoning-choice))
                                           '())))))))
                        (store! session)
                        ;; telemetry.md: a turn's outcome is recorded by the deployment's
                        ;; telemetry when it carries one. The record is the turn's, not the
                        ;; model's reasoning, and a deployment with no telemetry records
                        ;; nothing.
                        (observe-turn! root (session-field session 'id) outcome)
                        (unpack outcome)))))))
   (cons 'cancel
         ;; protocol.md §Session: a cancel stops the current turn, keeps the existing record.
         ;; The loop's stop is the agent-loop's: the run reports done with the reason it was
         ;; cancelled, which is not a failure.
         (lambda (session)
           ;; the loop's stop answers (done REASON) - the conclusion a run returns; the
           ;; protocol's answer to a cancel is the state it left the session in, so the
           ;; tagged value is unpacked the same way a prompt's conclusion is.
           (let ((entry (session-field session 'entry)))
             (and entry
                  (let* ((r ((service-ref loop 'stop) entry))
                         (state (if (and (pair? r) (eq? (car r) 'done))
                                    (car r)
                                    'done)))
                    (store! session)
                    (if (eq? state 'done) 'done state))))))
   (cons 'resume
         (lambda (id)
           ;; Load the record written at <state-dir>/<id>.scm and open an agent over it: a
           ;; session that outlives the process is one a later process picks up, and its next
           ;; prompt continues the conversation the record holds.
           (let* ((p (string-append state-dir "/" (session-id-text id) ".scm"))
                  (record (session-load (list 'path p)))
                  (created (apply (service-ref registry 'create)
                                  (list (list 'session record)
                                        (list 'config (list (list 'id id)))))))
             (unless (eq? (car created) 'created)
               (throw 'program-no-agent (cadr created)))
             (list 'session (cons 'id id) (cons 'record record)
                   (cons 'entry (agent-handle-agent (cadr created)))
                   (cons 'live #t)))))
   (cons 'history
         ;; protocol.md §Attach and history: one page of the projected history. The cursor is
         ;; opaque to the caller and is an entry id here; `order` is latest (the default) or
         ;; oldest; `limit` is capped by the caller (protocol-host). A cursor whose entry is no
         ;; longer in the surface answers `reset`.
         (lambda (session cursor limit order)
           (let* ((record (session-field session 'record))
                  (entries ((service-ref records 'entries) record))
                  (surface (filter visible-entry? entries))
                  (ordered (if (eq? order 'latest) (reverse surface) surface))
                  (n (length ordered))
                  (idx (if (not cursor)
                           0
                           (let loop ((xs ordered) (i 0))
                             (cond ((null? xs) #f)
                                   ((string=? (entry-id-of (car xs)) cursor) i)
                                   (else (loop (cdr xs) (+ i 1)))))))
                  (page (and idx
                             (let ((rest (drop ordered idx)))
                               ;; (take '() n) throws in this srfi-1: an empty page is its
                               ;; own answer, not an error.
                               ;; this srfi-1's take throws when the list is shorter than
                               ;; the count too: take at most what is there.
                               (take rest (min limit (length rest))))))
                  (more? (and idx page (< (+ idx (length page)) n)))
                  (next (and more?
                             (let ((rest (drop ordered (+ idx (length page)))))
                               (and (pair? rest) (entry-id-of (car rest)))))))
             ;; protocol.md 6Attach and history: items are projected messages, each with
             ;; seq and kind (6Updates names message / tool-call / result / done). The seq of
             ;; an item is its position in the whole session's surface, oldest first, so
             ;; the same entry keeps the same seq whichever page it is read on.
             (list (cons 'items
                         (if page
                             ;; protocol.md §Updates: seq increases within the session; an
                             ;; item's seq is its surface position, oldest first (1-based).
                             ;; The page is answered in that order too (webui folds items
                             ;; chronologically): `latest` selected the newest page, not a
                             ;; newest-first list.
                             (list->vector
                              (map (lambda (e)
                                     (entry->update
                                      (let loop ((xs surface) (i 1))
                                        (cond ((null? xs) 0)
                                              ((eq? (car xs) e) i)
                                              (else (loop (cdr xs) (+ i 1)))))
                                      e))
                                   (if (eq? order 'latest) (reverse page) page)))
                             (vector)))
                   ;; protocol-host.scm: a list of objects is written as an array only when it
                   ;; is a vector - a one-element list would be read as one alist object. The
                   ;; items page is a vector so the wire writes repeated <item> elements with
                   ;; one element too.
                   (cons 'seq n)
                   (cons 'cursor next)
                   (cons 'has_more more?)
                   (cons 'reset (not idx))))))
   (cons 'trajectory
         ;; protocol.md §Trajectory: one page of the record's own entries — the ledger, not the
         ;; projection. Every entry is answered, including the ones the projection passes over
         ;; (usage, todo, plugin:), and compaction does not drop them: the projection is a view
         ;; of the record, and the record keeps what it wrote.
         (lambda (session cursor limit order)
           (let* ((record (session-field session 'record))
                  (entries ((service-ref records 'entries) record))
                  (ordered (if (eq? order 'latest) (reverse entries) entries))
                  (n (length ordered))
                  (idx (if (not cursor)
                           0
                           (let loop ((xs ordered) (i 0))
                             (cond ((null? xs) #f)
                                   ((string=? (entry-id-of (car xs)) cursor) i)
                                   (else (loop (cdr xs) (+ i 1)))))))
                  (page (and idx
                             (let ((rest (drop ordered idx)))
                               (take rest (min limit (length rest))))))
                  (more? (and idx page (< (+ idx (length page)) n)))
                  (next (and more?
                             (let ((rest (drop ordered (+ idx (length page)))))
                               (and (pair? rest) (entry-id-of (car rest)))))))
             (list (cons 'items
                         (if page
                             (list->vector
                              (map (lambda (e)
                                     (list (cons 'id (entry-id-of e))
                                           (cons 'time (entry-time-of e))
                                           (cons 'kind (let ((k (entry-kind-of e)))
                                                         (if (symbol? k) (symbol->string k) k)))
                                           (cons 'producer (let ((p (entry-producer-of e)))
                                                             (if (symbol? p) (symbol->string p) p)))
                                           (cons 'content (entry-content-of e))))
                                   (if (eq? order 'latest) (reverse page) page)))
                             (vector)))
                   (cons 'cursor next)
                   (cons 'has_more more?)
                   (cons 'reset (not idx))))))
   (cons 'fork
         ;; protocol.md §Fork and rewind: a new session whose record keeps every entry before AT
         ;; (the entry id of the user input being acted on). The source record is untouched.
         (lambda (session at)
           (clone-session-into records registry store! session at #f)))
   (cons 'rewind
         ;; protocol.md §Fork and rewind: a fork whose branch becomes the current session. AT is
         ;; the entry id of the user input being acted on; TEXT is the new input appended.
         (lambda (session at text)
           (clone-session-into records registry store! session at text)))
   (cons 'models
         ;; protocol.md §Models: the models the deployment offers. The model layer holds the
         ;; list (llm's `models` config entry); this source hands it through.
         (lambda ()
           (if llm
               (catch #t (lambda () ((service-ref llm 'models))) (lambda (k . a) '()))
               '())))
   (cons 'skills
         ;; protocol.md §Skills: the skills the deployment offers, as name and summary. The
         ;; skill component holds the catalogue; it is the deployment's, not a session's, so
         ;; this takes no session. A deployment that registers no provider answers nothing —
         ;; an empty list, not an error.
         (lambda ()
           (let ((svc (and root (catch #t (lambda () (ctx-ref root 'eutopia-skill))
                                   (lambda (k . a) #f)))))
             (if (not svc)
                 '()
                 (catch #t (lambda () ((service-ref svc 'catalogue))) (lambda (k . a) '()))))))
   (cons 'mcp
         ;; protocol.md §MCP servers: the servers the deployment declares. The mcp component
         ;; answers its config's `servers`; a deployment that carries no mcp component declares
         ;; no server — an empty list, not an error.
         (lambda ()
           (let ((svc (and root (catch #t (lambda () (ctx-ref root 'eutopia-mcp))
                                   (lambda (k . a) #f)))))
             (if (not svc)
                 '()
                 (catch #t (lambda () ((service-ref svc 'servers))) (lambda (k . a) '()))))))
   (cons 'schedules
         ;; protocol.md §Schedules: the schedules the deployment declares. The schedule component
         ;; answers its config's `schedules`; a deployment that carries no schedule component
         ;; declares none — an empty list, not an error.
         (lambda ()
           (let ((svc (and root (catch #t (lambda () (ctx-ref root 'eutopia-schedule))
                                   (lambda (k . a) #f)))))
             (if (not svc)
                 '()
                 (catch #t (lambda () ((service-ref svc 'schedules))) (lambda (k . a) '()))))))
   (cons 'approval-preset
         ;; protocol.md §Approval: the approval preset the deployment runs. The approval
         ;; component reads it from its own configuration and answers it by name (approval.md
         ;; §Presets: "The surface may show which preset is in force"); a deployment that
         ;; named none has no preset in force, and that is an absence rather than an error.
         (lambda ()
           (let ((svc (and root (catch #t (lambda () (ctx-ref root 'eutopia-approval))
                                   (lambda (k . a) #f)))))
             (if (not svc)
                 #f
                 (catch #t (lambda () ((service-ref svc 'preset))) (lambda (k . a) #f))))))
   (cons 'mcp-connected
         ;; what the mcp component has actually registered against the registry right now — a
         ;; declared server whose connect has not run is not one this deployment has reached.
         (lambda ()
           (let ((svc (and root (catch #t (lambda () (ctx-ref root 'eutopia-mcp))
                                   (lambda (k . a) #f)))))
             (if (not svc)
                 '()
                 (catch #t (lambda () ((service-ref svc 'connected))) (lambda (k . a) '()))))))
   (cons 'pressure
         ;; protocol.md §Context pressure: what the session's next request will carry, and the
         ;; window it is measured against. The token meter computes it from the record and the
         ;; window the model layer states; a deployment that loaded no meter, or states no
         ;; window, has no reading to give — and says nothing rather than a fraction measured
         ;; against a limit that is not there.
         (lambda (session)
           (let* ((meter (and root
                              (catch #t (lambda () (ctx-ref root 'eutopia-token-meter))
                                (lambda (k . a) #f))))
                  (window (and llm
                               (catch #t (lambda () ((service-ref llm 'window)))
                                 (lambda (k . a) #f))))
                  (record (and session (session-field session 'record))))
             (if (and meter record window (exact-integer? window) (positive? window))
                 ((service-ref meter 'pressure) record #:window window)
                 '()))))
   (cons 'usage
         ;; protocol.md §Usage: what the session's calls cost, as the providers counted, and how
         ;; fast it is going. The totals are sums over the record's `usage` entries — the record
         ;; is the only source, and nothing here is estimated. `cache-read` is summed only over
         ;; the entries that reported one: a provider that never mentions a prompt cache
         ;; contributes nothing to it, and the answer then carries no `cache-read` at all rather
         ;; than a zero. `compactions` counts the record's `compact` entries, and `output-speed`
         ;; is measured from the record's own timestamps — a rate over nothing is absent, not 0.
         (lambda (session)
           (let ((record (and session (session-field session 'record))))
             (if (not record)
                 '()
                 (let* ((all (session-entries record))
                        (entries (filter (lambda (e) (eq? (entry-kind-of e) 'usage)) all))
                        (compactions (length (filter (lambda (e)
                                                       (eq? (entry-kind-of e) 'compact))
                                                     all)))
                        (total (lambda (key)
                                 (fold (lambda (e acc)
                                         (let ((v (assq key (entry-content-of e))))
                                           (if (and v (number? (cdr v)))
                                               (+ acc (cdr v)) acc)))
                                       0 entries)))
                        (cache (filter (lambda (e) (assq 'cache-read (entry-content-of e)))
                                       entries))
                        ;; One rate per call: the output tokens the call produced over the time
                        ;; from the entry before its own `usage` entry to that entry. A rate that
                        ;; spans no time is not a rate, so it is dropped rather than reported.
                        ;; A usage field is a dotted pair `(completion . n)`, so the value is the
                        ;; cdr — the same way the totals below read theirs.
                        (rates (let loop ((rest all) (previous #f) (acc '()))
                                 (cond ((null? rest) (reverse acc))
                                       ((and (eq? (entry-kind-of (car rest)) 'usage)
                                             previous)
                                        (let* ((e (car rest))
                                               (span (- (entry-time-of e) (entry-time-of previous)))
                                               (tokens (let ((v (assq 'completion (entry-content-of e))))
                                                         (and (pair? v) (number? (cdr v)) (cdr v)))))
                                          (loop (cdr rest) e
                                                (if (and tokens (> span 0))
                                                    (cons (quotient tokens span) acc)
                                                    acc))))
                                       (else (loop (cdr rest) (car rest) acc)))))
                        (speed (and (pair? rates)
                                    (quotient (apply + rates) (length rates)))))
                   (append
                    (if (null? entries)
                        ;; A session with no calls answers zeroes: zero is the honest total of
                        ;; nothing, and unlike a missing `cache-read` it does not say the
                        ;; providers were silent — there were no providers to be silent.
                        '((prompt . 0) (completion . 0))
                        (list (cons 'prompt (total 'prompt))
                              (cons 'completion (total 'completion))))
                    (list (cons 'compactions compactions))
                    (if (null? cache) '() (list (cons 'cache-read (total 'cache-read))))
                    (if speed (list (cons 'output-speed speed)) '())))))))
   (cons 'queue
         ;; protocol.md §Queue: what is waiting in the session's inbox, read as it stands. The
         ;; loop owns the inbox, so this asks it — the session carries the agent entry the inbox
         ;; belongs to. A session that never ran a turn has no inbox, and the answer is an empty
         ;; list: nothing is waiting because nothing was submitted.
         (lambda (session)
           (let* ((entry (and session (session-field session 'entry)))
                  (inbox (and entry loop (service-ref loop 'inbox))))
             (if (not inbox)
                 '()
                 (catch #t (lambda () (inbox entry)) (lambda (k . a) '()))))))
   (cons 'jobs
         ;; protocol.md §Jobs: the background jobs this session owns, read as they stand. The
         ;; jobs component owns the roster; the session is the owner label (jobs.md §Listing).
         ;; A deployment that loads no jobs component answers nothing — an empty list, not an
         ;; error — and a session that started no job answers the same.
         (lambda (session)
           (let* ((id (and session (session-field session 'id)))
                  (svc (and root (catch #t (lambda () (ctx-ref root 'eutopia-jobs))
                                       (lambda (k . a) #f))))
                  (list-op (and svc (service-ref svc 'list))))
             (if (not (and id list-op))
                 '()
                 (catch #t (lambda () (list-op id)) (lambda (k . a) '()))))))
   (cons 'config-describe
         ;; protocol.md §Configuration: the deployment's configuration, one entry per component.
         ;; The document is the deployment's configuration; the components it patches carry
         ;; the fields a settings surface can show.
         (lambda ()
           (catch #t
             (lambda ()
               (let* ((doc (document-read))
                      (patch (let ((p (assq 'patch (cdr doc)))) (and p (cdr p)))))
                 (map (lambda (entry)
                        (let* ((id (let ((p (assq 'id (cdr entry))))
                                  (and p (cadr p))))
                               (config (let ((p (assq 'config (cdr entry))))
                                      (and p (cadr p))))
                               (schema (schema-for doc id)))
                          (append
                           (list (cons 'id id)
                                 ;; A field is the document's `(key value)`; as data it is
                                 ;; one pair, so a decoder reads it as an object entry.
                                 (cons 'config (describe-config config)))
                           ;; What the component says its fields are: the kind of each field
                           ;; and, where the field is a choice, the values it accepts. A
                           ;; component that declares no schema answers none, and the
                           ;; surface draws a plain text field for it.
                           (if schema (list (cons 'schema schema)) '()))))
                      (filter settings-component? (or patch '())))))
             (lambda (k . a) '()))))
   (cons 'config-set
         ;; protocol.md §Configuration: change one field of one component's configuration,
         ;; whole and atomic. The field is an entry of that component's config list; the rest
         ;; of the document stays as it was. A component the document does not configure is
         ;; refused: the write does not happen, and the document is left as it was.
         (lambda (component field value)
           (let* ((doc (document-read))
                  (patch (let ((p (assq 'patch (cdr doc)))) (and p (cdr p))))
                  (named (lambda (entry)
                           (let ((id (let ((p (assq 'id (cdr entry))))
                                       (and p (cadr p)))))
                             (and id
                                  (equal? (if (symbol? id) (symbol->string id) id)
                                          (if (symbol? component)
                                              (symbol->string component)
                                              component))))))
                  (target (filter (lambda (e) (and (settings-component? e) (named e)))
                                  (or patch '()))))
             (when (null? target)
               (error "config/set: no component configured by that id" component))
             (let* ((key (if (string? field) (string->symbol field) field))
                    ;; The value arrives as wire text (protocol.md §Transport). The field's
                    ;; declared kind says what the text means: a number, a boolean, a name
                    ;; the document writes unquoted, a list. A value the kind does not
                    ;; admit is refused before the document is written.
                    (schema (schema-for doc (let ((p (assq 'id (cdr (car target)))))
                                              (and p (cadr p)))))
                    (typed (config-value-of-type (schema-type schema key) value key))
                    (changed-patch
                     (map (lambda (entry)
                            (if (and (pair? entry) (eq? (car entry) 'component) (named entry))
                                (let* ((c (let ((p (assq 'config (cdr entry))))
                                            (and p (cadr p))))
                                       (new-config (set-config-field (or c '()) key typed)))
                                  (cons 'component
                                        (append (list (list 'config new-config))
                                                (remove (lambda (p) (eq? (car p) 'config))
                                                        (cdr entry)))))
                                entry))
                          (or patch '())))
                    (changed (config-manager-set doc (list 'key 'patch)
                                                (list 'value changed-patch))))
               (document-write changed)
               typed))))
   (cons 'live? (lambda (session) (and (pair? session) (eq? (session-field session 'live) #t))))
   (cons 'close
         (lambda (session)
           (let ((p (and (pair? session) (assq 'live (cdr session)))))
             (when p (set-cdr! p #f)))
           #t)))))

(define (boot-sessions path)
  "PATH becomes a provider of sessions: (open) → a session; (prompt session text) → the loop's
   conclusion; (live? session) → whether it is still there; (close session) → end it.

   Returns a value shaped like the session source `booted` provides on the root context."
  (let* ((program (booted path))
         (sessions (program-field program 'sessions)))
    sessions))

;; ---------------------------------------------------------------------------
;; The surface a deployment declares: drive it
;; ---------------------------------------------------------------------------
;;
;; The launcher names one thing — the deployment's ipsitas document — and the document decides
;; the form: a document that assembles a protocol surface is served as that surface; one that
;; does not is a one-shot run. The launcher does not choose a form, because the form is a value
;; the document's profile and patch produce, and a flag would be a second place to say it.

(define* (boot-serve path #:optional surface)
  "PATH becomes a driver of the surface its document declares.

   The document's serve clauses decide which resident server it starts — `acp` (the ACP
   adapter), `direct` (the harness's own wire) or `web` (the interface server) — and its
   profile carries the default. Answers #f when the document declares no server: it is
   one-shot, and its entry is `boot`. Otherwise answers the procedure that serves the
   surface: it binds events to the surface's own notifier on the current output port and
   serves until the input ends."
  (let* ((program (booted path))
         (root (program-field program 'root))
         (doc (loader-read (list 'path path)))
         ;; Which surface is served: what the document's serve clauses say. A caller may
         ;; still name one with `#:surface` (a deployment that declares more than one, or a
         ;; launcher that wants the direct wire); with none named the document's first
         ;; serve is the one started.
         (declared (composition-servers-of doc))
         (key (or surface (and (pair? declared) (car declared))))
         ;; `web` serves protocol-direct too: the interface server is that wire's client
         ;; (a separate process, interface.md §The process model) and the harness side is
         ;; the direct wire.
         (surface (and key (catch #t (lambda () (ctx-ref root (case key
                                                                 ((direct web) 'eutopia-protocol-direct)
                                                                 ((acp) 'eutopia-protocol-acp)
                                                                 (else 'eutopia-protocol-direct))))
                                    (lambda (k . a) #f)))))
    (and surface
         (lambda ()
           (let ((notifier (service-ref surface 'notifier)))
             (if (and (eq? key 'web)
                      (equal? (getenv "EUTOPIA_WEB_TRANSPORT") "unix"))
                 ((service-ref surface 'serve-local)
                  (ctx-ref root 'eutopia-access) (ctx-ref root 'eutopia-home)
                  (lambda (client-notifier serve-client)
                    (parameterize ((current-direct-notifier client-notifier))
                      (serve-client))))
                 (if (memq key '(direct web))
                     (parameterize ((current-direct-notifier notifier))
                       ((service-ref surface 'serve)))
                     (parameterize ((current-event-sink (notifier)))
                       ((service-ref surface 'serve))))))))))
