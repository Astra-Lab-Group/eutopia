;;; eutopia-agent-loop — the loop itself.
;;;
;;; Written from docs/reference/agent.md §The loop.
;;;
;;; The loop stops when the model requests no further tool, or when the task is cancelled.
;;; There is no step budget, no goal detector, and no notion of "almost done".
;;;
;;; This module is where the two halves meet. The model layer returns content blocks and does
;;; not know what a tool is; the registry validates, admits and dispatches and does not know
;;; what a conversation is. The loop reads a block, keeps the text, turns each tool call into
;;; a call, and writes what happened to the record.
;;;
;;; It reaches neither half directly. A provider arrives as a procedure; tools arrive as three
;;; procedures behind one object. That is what lets this repository hold the loop without
;;; depending on the repository that owns the registry, and it is why a deployment can swap
;;; either without touching the loop.

(define-module (eutopia agent-loop)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module ((eutopia agent) #:hide (id role))
  #:use-module ((eutopia session) #:hide (id))
  #:use-module (eutopia session-projection)
  #:use-module (eutopia llm)
  #:export (
            component-provides component-version
            agent-loop-effect-body agent-loop-service
            agent-loop-start agent-loop-step agent-loop-run agent-loop-stop agent-loop-register-factory
            agent-loop-configure! tools-of compaction-of current-event-sink current-entry-sink
            agent-loop-submit! agent-loop-inbox agent-loop-drain! agent-loop-take!
            ;; The field reader a consumer of an agent needs: an agent is a list of fields,
            ;; and reading one by key is what a deployment does with what it was given.
            agent-value
            ;; keyword forms
            agent task reason))

(define-syntax agent
  (syntax-rules () ((_ value) (list 'agent value))))
(define-syntax task
  (syntax-rules () ((_ value) (list 'task value))))
(define-syntax reason
  (syntax-rules () ((_ value) (list 'reason value))))

(define (field fields key)
  "The value of KEY. A table may be written as dotted pairs or as two-element lists; both are
   association lists, and reading one as the other silently yields a list where a value was
   meant."
  (let ((p (and (list? fields) (assq key (filter pair? fields)))))
    (cond ((not p) #f)
          ((null? (cdr p)) #t)
          ((not (pair? (cdr p))) (cdr p))          ; dotted pair: (key . value)
          ((null? (cdr (cdr p))) (cadr p))         ; two-element list: (key value)
          (else (cdr p)))))

(define (agent-value entry key)
  ;; An agent is (agent (field ...) ...); each field may be a dotted pair or a two-element
  ;; list, and both mean the same thing.
  (let ((p (and (pair? entry) (assq key (filter pair? (cdr entry))))))
    (cond ((not p) #f)
          ((null? (cdr p)) #t)
          ((not (pair? (cdr p))) (cdr p))
          ((null? (cdr (cdr p))) (cadr p))
          (else (cdr p)))))

;; ---------------------------------------------------------------------------
;; What a run needs, supplied by the deployment
;; ---------------------------------------------------------------------------

;; "The model layer does not know tools exist" and "the registry does not drive" leave one
;; gap: something must hand the loop the model, the tools and the prompt. That is this
;; configuration, set once by whatever assembles the deployment. Nothing here reads a file or
;; opens a connection; a deployment that supplies nothing gets a loop that reports why rather
;; than one that looks like a task that finished.
(define *config* '())

(define (agent-loop-configure! . fields)
  "Supply what this loop drives.

   `provider`   — a procedure taking a request map, as the model layer expects
   `tools`      — a tool surface (see `tools-of`), or #f when the agent has none
   `compaction` — a compaction surface (see `compaction-of`), or #f when there is none
   `prompt`     — a procedure of the agent and the task returning the system prompt
   `window`     — the context window of the model in use
   `policy`     — the instance's policy: threshold, retain and target"
  (set! *config* fields)
  ;; model.md §The window of a model: the deployment states the window once, here, and the
  ;; model layer resolves it. The loop hands it over rather than keeping a copy, so one
  ;; statement and one default are in play rather than a value each component invents.
  (when (config-value 'provider)
    (let ((w (config-value 'window)))
      ;; One field, not a list of fields: `llm-configure!' takes the fields as its rest
      ;; arguments, so wrapping the field a second time would leave `assq' looking for the
      ;; symbol `window' inside a list that already holds one.
      (if w
          (llm-configure! (config-value 'provider) (list 'window w))
          (llm-configure! (config-value 'provider)))))
  ;; agent.md §Compaction: "`retain` is less than `threshold`. A deployment that retained
  ;; more than it compacts at would free nothing, so the pair is checked when the policy is
  ;; read."
  (let ((policy (config-value 'policy)))
    (when (and policy
               (not (< (policy-value policy 'retain)
                       (policy-value policy 'threshold))))
      (error "agent-loop: retain is less than threshold" policy)))
  ;; The model layer holds the provider rather than taking one per call: model.md's interface
  ;; has no such argument, and a provider that changed between calls would make a transcript
  ;; explainable only by knowing which call used which model.
  (list 'configured))

(define (config-value key) (field *config* key))

;; agent.md §Compaction: the three numbers come from the instance's `policy`, not from any
;; component's `config`, and a deployment that omits `policy` gets these. They are stated
;; here once; no other site supplies a number for one.
(define *policy-defaults* '((threshold . 0.8) (retain . 0.16) (target . 20000)))

(define (policy-value policy key)
  "The policy's value for KEY, this layer's default when the policy does not carry it."
  (let* ((fallback (let ((p (assq key *policy-defaults*))) (and p (cdr p))))
         (p (and (list? policy) (assq key (filter pair? policy)))))
    (if (and p (pair? (cdr p)) (number? (cadr p))) (cadr p) fallback)))

(define (compaction-of measure compact)
  "The compaction surface a deployment hands the loop: two procedures, no shared data.

   `measure` — (record window) => a pressure reading, an alist
   `compact` — (record range trigger target) => a compaction result, an alist

   The loop reads both results as data and never imports the meter or the compactor, which
   is what keeps this repository independent of the repository that owns them."
  (list (cons 'measure measure) (cons 'compact compact)))

(define (tools-of admit schemas run)
  "The tool surface a deployment hands the loop: three procedures, no shared data structure.

   `admit`   — (agent)                  => the declarations this step may use
   `schemas` — (declarations)           => what the model is offered
   `run`     — (calls record)           => the settled calls, in order

   The loop never learns what a declaration is made of. It asks what to offer, offers it, and
   hands back what the model asked for."
  (list (cons 'admit admit) (cons 'schemas schemas) (cons 'run run)))

(define (surface-value surface key)
  (let ((p (and (list? surface) (assq key surface)))) (and p (cdr p))))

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

;; A run holds the task it was started on, its state and whether its first turn has been
;; taken. The transcript is not kept here: it is read back from the record every turn, so a
;; resumed run re-reads its own history instead of keeping a second copy that can drift.
(define *runs* '())   ; (id . (field ...)), newest first

(define (run-of id)
  (let ((p (assq id *runs*))) (and p (cdr p))))

(define (run-state id)
  (let ((r (run-of id))) (and r (field r 'state))))

(define (set-run! id value)
  (set! *runs* (cons (cons id value) (remove (lambda (p) (equal? (car p) id)) *runs*))))

(define (update-run! id key value)
  (set-run! id (cons (cons key value) (remove (lambda (p) (eq? (car p) key)) (run-of id)))))

(define (agent-loop-start agent-entry . fields)
  "Start driving AGENT_ENTRY on TASK. The loop does not decide when to stop."
  (let ((identity (agent-value agent-entry 'id))
        (t (field fields 'task)))
    (when (not identity) (error "agent-loop: an agent has an id"))
    (when (not t) (error "agent-loop: a start needs a task"))
    (set-run! identity (append
                        (list (cons 'task t) (cons 'state 'running) (cons 'opened #f))
                        ;; protocol.md §Models: a session's model is the session's own
                        ;; choice and travels with the run; a run started without one uses
                        ;; the deployment's configured model.
                        (let ((m (field fields 'model))
                              (r (field fields 'reasoning)))
                          (append (if m (list (cons 'model m)) '())
                                  (if r (list (cons 'reasoning r)) '())))))
    ;; The task is the first entry of the record. Writing it here rather than on the first
    ;; turn means a run that is started and then resumed still has its task at the beginning.
    (record-task! (record-of (agent-value agent-entry 'session)) t)
    (list 'started identity t)))

(define (agent-loop-stop agent-entry . fields)
  "Stop. A cancelled run reports done with the reason it was cancelled, which is not a failure."
  (let ((identity (agent-value agent-entry 'id))
        (why (field fields 'reason)))
    (set-run! identity (list (cons 'state 'stopped)))
    (list 'done (or why 'cancelled))))

;; ---------------------------------------------------------------------------
;; The inbox, and the four input modes
;; ---------------------------------------------------------------------------
;;
;; input-modes.md: ownership answers who may write; a mode answers what happens when they
;; do. A message submitted to a run lands in its inbox, and the loop takes it at the point
;; the mode names — a turn of its own (`queue`), the next step of the running turn
;; (`steer`). `interrupt` is `agent-loop-stop` with the queued work kept: stopping cancels the
;; turn, it does not empty the inbox.
;;
;; An inbox is per run identity, and it is a list of (mode . text) pairs in arrival order.

(define *inboxes* '())   ; (id . ((mode . text) ...)) oldest first

(define (inbox-of id)
  (let ((p (assq id *inboxes*)))
    (and p (cdr p))))

(define (set-inbox! id entries)
  (set! *inboxes* (cons (cons id entries)
                        (remove (lambda (p) (equal? (car p) id)) *inboxes*)))
  entries)

(define (agent-loop-inbox agent-entry)
  "What is waiting in AGENT_ENTRY's inbox, oldest first: a list of (mode . text)."
  (or (inbox-of (agent-value agent-entry 'id)) '()))

(define (agent-loop-submit! agent-entry mode text)
  "Put a message into AGENT_ENTRY's inbox under MODE.

   MODE is one of `queue`, `steer`, `interrupt` (input-modes.md). `interrupt` stops the
   running turn at once and keeps what was queued: the interrupt itself is not a message
   and is not queued, but the message it carries is appended as the message that follows
   the stop, so the inbox holds one more entry than it did. The others are appended in
   arrival order and the loop takes them at the point their mode names.

   A mode needs a running turn: `steer` steers one, `interrupt` interrupts one, `queue` follows
   one. With no turn running none of them is available and the message is refused, because a
   mode whose subject does not exist would otherwise sit in the inbox until some later, unrelated
   turn took it (input-modes.md §Whether a turn is running decides what is available)."
  (let ((identity (agent-value agent-entry 'id)))
    (unless identity (error "agent-loop: an agent has an id"))
    (cond
     ((not (run-state identity))
      (error "agent-loop: no turn is running to" mode))
     ((eq? mode 'interrupt)
      ;; input-modes.md §The three behaviours, in order: the interrupting message "waits in
      ;; the inbox, and the turn that was stopped sends it when it reports `done`". It is
      ;; appended before the stop so the turn being stopped — still walking, and reporting
      ;; `done` at its next step — is the one that takes it; a turn that had already ended
      ;; leaves it for the next start. It goes in as `queue` because that is the drain that
      ;; takes it, and a message waiting to follow the stop is what a queued message is.
      (set-inbox! identity (append (or (inbox-of identity) '())
                                   (list (cons 'queue text))))
      (agent-loop-stop agent-entry)
      (list 'interrupted))
     ((memq mode '(queue steer))
      (set-inbox! identity (append (or (inbox-of identity) '()) (list (cons mode text))))
      (list 'accepted mode))
     (else (error "agent-loop: not an input mode" mode)))))

(define (agent-loop-drain! agent-entry mode)
  "Take every message of MODE out of the inbox, oldest first."
  (let* ((identity (agent-value agent-entry 'id))
         (entries (or (inbox-of identity) '()))
         (mine (filter (lambda (e) (eq? (car e) mode)) entries))
         (rest (filter (lambda (e) (not (eq? (car e) mode))) entries)))
    (set-inbox! identity rest)
    (map cdr mine)))

(define (agent-loop-take! agent-entry mode)
  "Take the oldest message of MODE out of the inbox, or #f when there is none."
  (let* ((identity (agent-value agent-entry 'id))
         (entries (or (inbox-of identity) '()))
         (mine (filter (lambda (e) (eq? (car e) mode)) entries)))
    (if (null? mine)
        #f
        (let ((first (car mine)))
          (set-inbox! identity
                      (remove (lambda (e) (eq? e first)) entries))
          (cdr first)))))

;; ---------------------------------------------------------------------------
;; The step
;; ---------------------------------------------------------------------------

(define (agent-loop-step agent-entry)
  "One step. A step reports either that the loop continues or that it is done, and a done step
   carries the conclusion. It reports one of those two, never both and never neither.

   One step is one model call. When the model asks for tools, they run, their results enter
   the record, and the step reports `continue` — the next step calls the model again with
   those results. When it asks for none, the loop is done: nothing counts steps, because the
   model's own answer is the only end condition there is."
  (let* ((identity (agent-value agent-entry 'id))
         (state (run-state identity))
         (registry (config-value 'provider)))
    (cond
     ((not state) (error "agent-loop: the agent was not started"))
     ((eq? state 'stopped) (list 'done 'cancelled))
     ((not registry) (list 'done (list 'failed 'no-provider)))
     (else (run-one-turn agent-entry identity)))))

;; ---------------------------------------------------------------------------
;; Driving the loop to the end
;; ---------------------------------------------------------------------------

(define (agent-loop-run agent-entry . fields)
  "Start the task and step until a step reports `done`, then return what that step carried —
   the conclusion, or the failure.

   It adds no end condition the loop did not have: the model's own answer still ends it. No
   step budget appears either, because a caller asking for one call has not asked for a limit;
   a caller that wants a turn at a time uses `agent-loop-step`.

   A step reports one of two things, never both and never neither, so a step that reports
   neither is an error here rather than a loop that walks forever.

   A message queued while the turn ran (`queue`) is a turn of its own after this one
   (input-modes.md): when a step reports `done` and the inbox holds one, the loop starts it
   and keeps walking, and the result the caller receives is that last turn's."
  (apply agent-loop-start agent-entry fields)
  (let walk ()
    (let ((step (agent-loop-step agent-entry)))
      (cond ((eq? (car step) 'done)
             (let ((queued (agent-loop-take! agent-entry 'queue)))
               (if queued
                   (begin
                     (record-task! (record-of (agent-value agent-entry 'session)) queued)
                     (set-run! (agent-value agent-entry 'id)
                               (list (cons 'task queued) (cons 'state 'running)
                                     (cons 'opened #t)))
                     (walk))
                   (cadr step))))
            ((eq? (car step) 'continue) (walk))
            (else (error "agent-loop-run: a step reported neither continue nor done" step))))))

;; ---------------------------------------------------------------------------
;; Compaction
;; ---------------------------------------------------------------------------

(define (reading-of reading key)
  "A pressure reading's value for KEY. A reading is a list whose head is the tag `pressure`
   followed by dotted pairs, so the lookup starts past the tag — `assq` needs a list of
   pairs and raises on the tag itself."
  (let ((p (and (list? reading) (assq key (cdr reading)))))
    (and p (cdr p))))

(define (choose-range reading policy window)
  "The range to replace: every surface position the retention rule does not keep.

   agent.md §Compaction: the rule is session.md's — the most recent positions are never
   compacted. The loop walks from the newest position, adding the meter's cost for each,
   and stops when the total reaches `retain`'s share of the window. What remains, from the
   oldest position up to the last one it did not keep, is the range handed to compaction.

   `retain` is less than `threshold`, which is checked when the policy is read, so a
   surface that has reached the threshold has always accumulated enough to stop."
  (let* ((positions (reading-of reading 'positions))
         (budget (inexact->exact (round (* (policy-value policy 'retain) window)))))
    (and (list? positions)
         (let walk ((i (length positions)) (acc 0))
           (if (< i 1)
               #f
               (let ((next (+ acc (list-ref positions (- i 1)))))
                 (if (>= next budget)
                     (let ((last-replaced (- i 1)))
                       (and (>= last-replaced 1) (cons 1 last-replaced)))
                     (walk (- i 1) next))))))))

(define (compact-if-due! record compaction policy trigger)
  "Compact when the meter says the surface has reached the threshold, or when TRIGGER is
   `overflow` and the provider has already refused the request.

   Returns the compaction's result, or #f when nothing was compacted. The loop decides;
   the compactor executes the replacement it is handed."
  (and compaction
       (let* ((window (llm-window))
              (reading ((surface-value compaction 'measure) record window))
              (fraction (reading-of reading 'fraction))
              (due? (or (eq? trigger 'overflow)
                        (and (number? fraction)
                             (>= fraction (policy-value policy 'threshold))))))
         (and due?
              (let ((range (choose-range reading policy window)))
                (and range
                     ((surface-value compaction 'compact)
                      record range trigger (policy-value policy 'target))))))))

;; agent.md, the run's event sink: the loop reads what a run binds and registers nothing. What
;; the loop decides is the value it supplies, not the shape of the request: llm-call always
;; carries an on-event field, because its own retry rule needs to observe whether a call produced
;; output. With no binding the loop supplies nothing, and the model layer's default swallows it.
(define current-event-sink (make-parameter #f))

;; Record observers receive the allocated id only after the append succeeds. The hook is the
;; record's own, not this module's: a tool that appends a snapshot writes through
;; `session-append` too, so one observer sees every entry however it was written.
(define current-entry-sink (make-parameter #f))
(define (append-observed! record entry)
  (parameterize ((current-append-observer (current-entry-sink)))
    (session-append record entry))
  entry)

(define (run-one-turn agent-entry identity)
  (let* ((surface (config-value 'tools))
         (compaction (config-value 'compaction))
         (policy (config-value 'policy))
         (prompt-fn (config-value 'prompt))
         (turn-fn (config-value 'turn))
         (record (record-of (agent-value agent-entry 'session)))
         (task-value (field (run-of identity) 'task))
         (task-text (let ((p (and (list? task-value) (assq 'text task-value))))
                      (if p (cdr p) task-value))))
    ;; input-modes.md: `steer` joins the turn that is running. It becomes an `input` entry of
    ;; the record, so the projection hands it to the model — the record is the only transcript,
    ;; so a steered message that was not written down would be a message the next turn cannot
    ;; see.
    (for-each (lambda (text) (record-input! record text))
              (agent-loop-drain! agent-entry 'steer))
    ;; agent.md §Compaction: "Compaction runs before the next model call." The meter
    ;; reports the fraction; at the threshold the loop compacts and then calls the model
    ;; with the smaller surface.
    (compact-if-due! record compaction policy 'pressure)
    (let call ((recovered? #f))
      (let* ((history (transcript-of agent-entry identity))
             (system-text (and prompt-fn (prompt-fn agent-entry task-text)))
             ;; Text that follows the session goes after everything it could invalidate: a
             ;; prompt cache matches a prefix that runs through every earlier message, so a
             ;; part that changes mid-session belongs at the end, never in the prompt.
             (turn-text (and turn-fn (turn-fn agent-entry task-text)))
             (conversation (append
                            (if system-text
                                (list (llm-message (role 'system)
                                                   (content (list (text-block system-text)))))
                                '())
                            history
                            (if (and (string? turn-text) (not (string=? turn-text "")))
                                (list (llm-message (role 'user)
                                                   (content (list (text-block turn-text)))))
                                '())))
             ;; agent.md §The tool surface: `admit` is given the run's cancellation signal, so a
             ;; condition that observes it does not wait on work a cancelled run will not read.
             (signal (lambda () (eq? (run-state identity) 'stopped)))
             (admitted (if surface
                           ((surface-value surface 'admit) agent-entry signal)
                           '()))
             (model-choice (field (run-of identity) 'model))
             (reasoning-choice (field (run-of identity) 'reasoning))
             (reply (apply llm-call
                           (append
                            (list (messages conversation)
                                  (tools (if surface
                                             ((surface-value surface 'schemas) admitted)
                                             '()))
                                  ;; agent.md §Usage: the provider reports, the session
                                  ;; records. The handler is always installed — not only
                                  ;; while a stream is listening — because the record keeps
                                  ;; the count whether or not anything is being shown. A
                                  ;; `usage` event is written down as an entry first, then
                                  ;; handed to the sink when there is one.
                                  (on-event
                                   (lambda (event)
                                     (let ((kind (if (and (list? event) (every pair? event))
                                                     (assq-ref event 'event) (car event))))
                                       (when (eq? kind 'usage)
                                         (record-usage-entry! record event))
                                       (when (current-event-sink)
                                         ((current-event-sink) event))))))
                            ;; protocol.md §Models: the session's own model travels with
                            ;; the call; a run with no choice leaves the deployment's
                            ;; configured model in force.
                            (if model-choice (list (list 'model model-choice)) '())
                            (if reasoning-choice (list (list 'reasoning reasoning-choice)) '())))))
        (cond
         ((failure? reply)
          (if (and (eq? (failure-kind-of reply) 'context-too-long)
                   compaction
                   (not recovered?))
              ;; agent.md §When the provider refuses for length: compact the range it
              ;; would have compacted anyway, record the trigger as `overflow`, and call
              ;; again. The second call builds its conversation from the record, so it
              ;; carries whatever the compaction just replaced.
              (begin
                (compact-if-due! record compaction policy 'overflow)
                (call #t))
              (list 'done (list 'failed (failure-kind-of reply)))))
         (else
          (let* ((blocks (block-content-of reply))
                 (text (text-of blocks))
                 (calls (tool-call-blocks-of blocks)))
            (record-assistant! record text calls)
            (if (null? calls)
                (begin
                  (record-conclusion! record text)
                  (update-run! identity 'opened #t)
                  (list 'done (list 'concluded text)))
                (begin
                  (run-calls! record surface calls identity)
                  (update-run! identity 'opened #t)
                  (list 'continue))))))))))

(define (transcript-of agent-entry identity)
  "The conversation so far, as messages the model layer accepts.

   What the model sees is the surface, not the record: session.md §Projection, and a
   `compact` entry stops the positions it names from appearing. Reading the projection
   rather than the raw entries is what makes a compacted run send a smaller conversation,
   which is the whole point of compacting one."
  (let* ((sess (agent-value agent-entry 'session))
         (record (and sess (record-of sess))))
    (if (not record)
        '()
        (let ((projected (session-project record)))
          (map (lambda (m)
                 (let* ((role (let ((p (assq 'role m))) (and p (cdr p))))
                        (content (let ((p (assq 'content m))) (and p (cdr p)))))
                   (llm-message
                    (list 'role role)
                    ;; session.md §Record entries: a tool result carries the call it answers.
                    ;; The message keeps that identifier, because a provider that receives the
                    ;; text alone has nothing to attach it to.
                    (list 'content
                          (if (eq? role 'tool)
                              (list (tool-result-block
                                     (list 'id (let ((p (and (list? content) (assq 'id content))))
                                                 (and p (cdr p))))
                                     (list 'content
                                           (let ((p (and (list? content) (assq 'text content))))
                                             (and p (cdr p))))))
                              (blocks-of-text content))))))
               projected)))))

(define (record-of sess)
  "The record an agent's session field refers to. A session may be the record itself, a
   session object that holds one, or nothing at all; a run with no record still runs — it
   simply has nowhere to write, which is a deployment's choice, not an error."
  (cond ((not sess) #f)
        ((record? sess) sess)
        ((and (pair? sess) (eq? (car sess) 'record)) sess)
        ((and (pair? sess) (eq? (car sess) 'session))
         (let ((p (assq 'record (cdr sess)))) (and p (cadr p))))
        (else #f)))

(define (entry->message e)
  "One record entry as a message. A tool call and its result are separate entries, and both
   must be present for a provider to make sense of the turn.

   An entry's content is a value: a task is text, a reply carries text and calls, a result
   is what the tool produced. Turning one into blocks is this function's whole job."
  (let ((kind (entry-kind-of e))
        (body (entry-content-of e))
        (role-value (case (entry-kind-of e)
                      ((task) 'user)
                      ((reply tool-call) 'assistant)
                      ((tool-result) 'tool)
                      (else 'system))))
    (llm-message (list 'role role-value)
                 (list 'content (blocks-of-text body)))))

(define (blocks-of-text content)
  "CONTENT as a list of blocks. Already blocks stay as they are; anything else is text.

   A reply's content is its text and the calls it requested (agent.md §What the record
   holds): the blocks are a text block, when it said anything, and a tool-call block per
   call. A provider that receives a tool result must find the assistant turn that asked for
   it, and the call lives in that turn."
  (cond ((not content) (list (text-block "")))
        ((and (list? content) (every block? content) (pair? content)) content)
        ((and (list? content) (assq 'text content))
         (append
          (let ((text (cdr (assq 'text content))))
            (if (and (string? text) (not (string-null? text)))
                (list (text-block text))
                '()))
          (let ((calls (let ((p (assq 'calls content))) (and p (cdr p)))))
            (if (list? calls)
                (map (lambda (c)
                       (tool-call-block (list 'id (call-field c 'id))
                                        (list 'name (call-field c 'name))
                                        (list 'arguments (call-field c 'arguments))))
                     calls)
                '()))))
        ((string? content) (list (text-block content)))
        (else (list (text-block (format #f "~a" content))))))

(define (record-conclusion! record text)
  "The task's answer, appended when the model asks for no further tool."
  (when record
    (append-observed! record
                    (session-entry (kind 'conclusion)
                                   (content text)
                                   (producer 'model)))))

(define (record-input! record text)
  "A message a writer put into the conversation under `steer`. It is an `input` entry so the
   projection shows it to the model (input-modes.md)."
  (when (and record text)
    (append-observed! record
                    (session-entry (kind 'input)
                                   (content text)
                                   (producer 'user)))))

(define (record-task! record task-value)
  "The task, once, at the start of the record. A resumed run reads it back rather than
   remembering it, so the first message of a conversation survives a restart."
  (when (and record task-value)
    (append-observed! record
                    (session-entry (kind 'task)
                                   (content task-value)
                                   (producer 'user)))))

(define (tool-call-blocks-of blocks)
  "Every tool call block a message carries, in order. Reading them here is the loop's whole
   contribution to the tool protocol; the blocks stay blocks until they are handed to a
   surface, which is what keeps this function from knowing a call's fields."
  (filter block-tool-call blocks))

(define (text-of blocks)
  (string-concatenate (filter-map block-text blocks)))

(define (block-content-of message)
  "The blocks inside a message. A provider returns a message; the loop reads its content
   through the model layer's own accessor rather than unwrapping the block itself."
  (or (message-content message)
      (and (list? message)
           (every (lambda (x) (and (pair? x) (eq? (car x) 'block))) message)
           message)
      '()))

(define (record-assistant! record text calls)
  "What the model said, before its calls run: the text and the calls are one turn, and a
   record that kept only the text would lose what the turn asked for."
  (when record
    (append-observed! record
                    (session-entry (kind 'reply)
                                   (content (list (cons 'text text)
                                                  (cons 'calls (map call-fields calls))))
                                   (producer 'model)))))

(define (record-usage-entry! record event)
  "What the provider counted for the call, as a `usage` entry (session.md §Record entries).

   The counts are the provider's own: `prompt` and `completion` always, `cache-read` only
   when the provider reported one. A provider that says nothing about its cache writes no
   `cache-read`, because a zero and a silent provider are different facts. The entry is
   bookkeeping, not conversation — it is written for the record and never sent to a model."
  (when record
    (let* ((usage (if (and (list? event) (every pair? event))
                      (filter pair? event)
                      (cdr event)))
           (counts (filter (lambda (f) (memq (car f) '(prompt completion cache-read))) usage)))
      (when (pair? counts)
        (append-observed! record
                          (session-entry (kind 'usage)
                                         (content counts)
                                         (producer 'provider)))))))

(define (run-calls! record surface calls identity)
  "Run every call the turn requested, then record each result. Results are recorded even when
   a call was refused: a refusal is an answer the model must see, or it will ask again."
  (when (and surface record)
    (let ((fields-list (map call-fields calls)))
      ;; Approval can block dispatch. Record the calls first.
      (for-each
       (lambda (fields)
         (append-observed!
          record (session-entry (kind 'tool-call)
                                (content (map (lambda (key) (cons key (call-field fields key)))
                                              '(id name arguments)))
                                (producer 'model))))
       fields-list)
      (let ((settled ((surface-value surface 'run) fields-list record)))
        (for-each
         (lambda (fields answered)
           (let* ((result (call-field answered 'result))
                  (status (cond ((memq (call-field result 'error-id)
                                       '(permission-refused approval-refused confinement-refused))
                                 'refused)
                                (else (or (call-field result 'status) 'error)))))
             (append-observed!
              record (session-entry (kind 'tool-result)
                                    (content (list (cons 'id (call-field fields 'id))
                                                   (cons 'name (call-field fields 'name))
                                                   (cons 'status status)
                                                   (cons 'text (call-report answered))))
                                    (producer 'tool)))))
         fields-list settled)))))

(define (call-fields c)
  "A tool call block as the call form a tool surface accepts. The block is an opaque value;
   the call it carries is what a tool surface is given.

   A call's arguments are passed through as the model produced them — an association list
   of argument names to values. They are not interpreted here: validation belongs to the
   registry, and a loop that pre-digested them would have to know every tool's schema."
  (let ((payload (block-tool-call c)))
    (if payload
        ;; registry.md §The call: the call is tagged and its fields are two-element lists, which
        ;; is the shape the registry reads. The block's payload is the model layer's shape; this
        ;; is where one becomes the other, and it is the only place that conversion happens.
        (list 'call
              (list 'id (call-payload-field payload 'id))
              ;; The registry knows a tool by a symbol, because a document names it with one; a
              ;; model produces a name as text. This is the conversion point for a call's fields,
              ;; and a name left as text never matches a declaration compared with eq?.
              (list 'name (let ((n (call-payload-field payload 'name)))
                            (if (string? n) (string->symbol n) n)))
              (list 'arguments (call-arguments-of payload)))
        '())))

(define (call-payload-field payload key)
  (let ((p (and (list? payload) (assq key payload))))
    (and p (if (pair? (cdr p))
               (if (null? (cdr (cdr p))) (cadr p) (cdr p))
               (cdr p)))))

(define (call-arguments-of payload)
  "The arguments a call carries, as the association list the model produced."
  (let ((v (call-payload-field payload 'arguments)))
    (cond ((not v) '())
          ((and (list? v) (every pair? v)) v)
          ((pair? v) (list v))
          (else '()))))

;; registry.md §The call: a call is tagged and its fields are two-element lists, so `(name
;; terminal)` yields `terminal`. A surface that answers with fields alone is read the same way:
;; the field is what matters, not how many shapes have carried it.
(define (call-field c key)
  (let ((p (and (list? c) (assq key (filter pair? c)))))
    (cond ((not p) #f)
          ((and (pair? (cdr p)) (null? (cddr p))) (cadr p))
          ((pair? (cdr p)) (cdr p))
          (else (cdr p)))))

(define (call-id-of c) (call-field c 'id))
(define (call-name-of c) (call-field c 'name))

(define (call-report c)
  "What the model is told a call produced, as text it can read.

   registry.md §The result: a settled call carries a result, and the result's content blocks are
   what enters the record. This flattens them to something a transcript can hold, and a call that
   settled with nothing to say reports that rather than inventing a sentence."
  ;; A surface that answered with nothing at all is not a call that succeeded: saying `done`
  ;; would tell the model a tool ran when none did.
  (if (not (list? c))
      "no result"
      (let* ((result (call-field c 'result))
         (content (and result (call-field result 'content)))
         (status (and result (call-field result 'status)))
         (reason (and result (call-field result 'reason))))
    (cond ((string? content) content)
          ((not (list? content))
           ;; A call that settled with nothing to say reports that, and one that settled badly
           ;; says why: a model told only "done" would ask the same question again.
           (cond ((and status (not (eq? status 'ok)))
                  (format #f "~a: ~a" status (or reason status)))
                 (else "done")))
          (else
           (let ((texts (filter-map
                         (lambda (b)
                           (cond ((and (block? b) (eq? (block-kind b) 'text)) (block-payload b))
                                 ((string? b) b)
                                 (else #f)))
                         content)))
             (if (null? texts)
                 (if (and status (not (eq? status 'ok)))
                     (format #f "~a: ~a" status (or reason status))
                     "done")
                 (string-join texts "\n"))))))))

(define *entry-counter* 0)

(define (next-entry-id record)
  (set! *entry-counter* (+ *entry-counter* 1))
  (format #f "e~a-~a" (or (and record (record-id-of record)) "s") *entry-counter*))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-agent-loop))
(define (component-version) "0.2.0")

(define (agent-loop-service)
  "What a consumer of this component may call."
  (list 'service
        (cons 'start agent-loop-start)
        (cons 'step agent-loop-step)
        (cons 'stop agent-loop-stop)
        ;; agent.md §Where the provider comes from: the composition wires the model service's
        ;; call into the loop. It needs a way to say so, and that is what this is.
        (cons 'run agent-loop-run)
        ;; input-modes.md: a message the writer sends under one of the modes.
        (cons 'submit! agent-loop-submit!)
        ;; input-modes.md: what is waiting, oldest first — the loop's own state, read as it
        ;; stands. A surface that shows a queue reads it here rather than reaching in.
        (cons 'inbox agent-loop-inbox)
        (cons 'configure! agent-loop-configure!)
        ;; What a policy states for one of the three numbers, or this layer's default when
        ;; it does not state one. A deployment reading its own thresholds asks here.
        (cons 'policy-value policy-value)))

(define (agent-loop-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`.

   agent.md: \"The loop registers that factory.\" A deployment that loads the loop registers how
   to build an agent, because the registry does not know how to run one and the loop is what
   does. Registering at activation rather than at the first step means a document that names
   the loop has a working `agent-create` before any task starts."
  (agent-register-factory
   (lambda (session cfg)
     (list 'agent
           (list 'id (or (let ((p (and (pair? cfg) (assq 'id cfg)))) (and p (cadr p)))
                         'agent))
           (list 'session session)
           (list 'role (or (let ((p (and (pair? cfg) (assq 'role cfg)))) (and p (cadr p)))
                           'executor)))))
  (ctx-provide ctx 'eutopia-agent-loop (agent-loop-service)))

