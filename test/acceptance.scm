;;; eutopia-acceptance — 0.1.0 assembled and driven.
;;;
;;; The per-repository checks prove each component against its own contract. This proves
;;; something they cannot: that the components, wired in the order a deployment wires them,
;;; carry a task from a prompt to a written record.
;;;
;;; The model is scripted, not networked. A provider is a procedure, so a procedure answering
;;; from a list is a provider in every way that matters here — the loop cannot tell them
;;; apart, and this runs with no key, no network and no cost.
;;;
;;; The tools are a surface, not the registry repository: the loop is given three procedures.
;;; That is the seam the architecture drew, and using it here means this file would still be
;;; correct if the registry were replaced wholesale.

(define-module (test acceptance)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module ((eutopia llm) #:hide (id name content arguments))
  #:use-module (eutopia session)
  #:use-module ((eutopia agent) #:hide (id))
  #:use-module (eutopia session-persistence)
  #:use-module (eutopia agent-loop)
  #:use-module (eutopia program)
  #:use-module ((norma) #:select (read-vocabulary-file))
  #:use-module ((session) #:select (set-scopes! session-path)))

;; ---------------------------------------------------------------------------
;; A harness, small enough to read
;; ---------------------------------------------------------------------------

(define *passed* 0)
(define *failed* 0)
(define *current* "")

;; A check's body is syntax, not a value: it must not run while the argument is evaluated,
;; or the first check would execute during module load and its failure would be reported
;; against whichever check happened to be first.
(define *last-backtrace* "")

(define-syntax check-that
  (syntax-rules ()
    ((_ name body ...)
     (begin
       (format #t "… ~a~%" name)
       (catch #t
         (lambda ()
           (if (begin body ...)
               (begin (set! *passed* (+ *passed* 1)) (format #t "ok ~a~%" name))
               (begin (set! *failed* (+ *failed* 1)) (format #t "FAIL ~a~%" name))))
         (lambda (key . args)
           (set! *failed* (+ *failed* 1))
           (format #t "FAIL ~a — ~a ~s~%" name key
                   (if (null? args) "" (car args))))
         (lambda (key . args)
           (set! *last-backtrace* (with-output-to-string (lambda () (backtrace))))))))))

;; ---------------------------------------------------------------------------
;; A scripted model
;; ---------------------------------------------------------------------------

;; A provider receives the request map the model layer builds and answers with a message. The
;; script is a list of answers; each call takes the next, and every request is kept so a
;; check can assert what the loop actually sent rather than what it meant to send.
;; A scripted provider answers from a list and appends each request to a box the caller owns.
;; Splitting "answer" from "record" this way means a check never has to ask the provider for
;; its history, and no question about procedure identity arises.
(define (make-recorder)
  "A box that holds requests in the order they arrived, newest first."
  (list 'requests))

(define (record! box request)
  (set-cdr! box (cons request (cdr box))))

(define (recorded box)
  (reverse (cdr box)))

(define (make-provider box answers)
  "A provider that answers from ANSWERS and records each request into BOX."
  (let ((remaining answers))
    (lambda (request)
      (record! box request)
      (cond ((null? remaining) (error "the script ran out of answers"))
            (else (let ((a (car remaining)))
                    (set! remaining (cdr remaining))
                    a))))))

(define (text-reply text)
  (llm-message (list 'role 'assistant)
               (list 'content (list (text-block text)))))

(define (call-reply call-id tool-name tool-args)
  "A model turn requesting one tool. The fields are written as association lists because the
   shorthand forms in this vocabulary share names with ordinary parameters — `id`, `name`,
   `arguments` — and a parameter of that name shadows the syntax meant to read it. The plain
   form has no such collision and is the one a provider adapter can copy."
  (llm-message
   (list 'role 'assistant)
   (list 'content
         (list (tool-call-block (list 'id call-id)
                                (list 'name tool-name)
                                (list 'arguments tool-args))))))

(define (requests-messages r) (let ((p (assq 'messages r))) (and p (cdr p))))
(define (requests-tools r) (let ((p (assq 'tools r))) (and p (cdr p))))

;; `message-role` and `message-content` come from the model layer. A test that re-derived
;; them from a message's association list would be asserting against its own copy of the
;; shape rather than against the layer's, and would keep passing after the shape changed.
;;; A message as the text a person would read. A tool result is a block of its own -- it names
;;; the call it answers -- so its content is read here too; the identifier is not text.
(define (block-as-text b)
  (or (block-text b)
      (let ((p (and (block? b) (eq? (block-kind b) 'tool-result) (block-payload b))))
        (and p (let ((q (assq 'content p))) (and q (cdr q)))))))

(define (message-text m)
  (apply string-append
         (filter-map block-as-text (or (message-content m) '()))))

;; ---------------------------------------------------------------------------
;; A tool surface
;; ---------------------------------------------------------------------------

;; Three procedures, exactly as the loop documents. The declarations are pairs and the loop
;; never looks inside them: it asks what to offer, offers it, and hands back what was asked.
(define (make-surface table)
  (let ((declarations (map (lambda (p) (cons (car p) (cdr p))) table)))
    (tools-of
     ;; admit: every tool is always available in this deployment
     (lambda (agent-entry signal) declarations)
     ;; schemas: the model is offered these
     (lambda (admitted)
       (map (lambda (d)
              (list (cons 'name (car d))
                    (cons 'description (let ((x (assq 'description (cdr d)))) (and x (cdr x))))
                    (cons 'parameters (let ((x (assq 'parameters (cdr d)))) (and x (cdr x))))))
            admitted))
     ;; run: settle each call and report what happened, in the order given
     (lambda (calls record)
       (map (lambda (c)
              (let* ((name (call-field c 'name))
                     (args (call-field c 'arguments))
                     (id (call-field c 'id))
                     (entry (assq name table))
                     (body (and entry (assq 'execute (cdr entry)))))
                ;; registry.md §The result: a settled call carries a result, and it is a result
                ;; in the registry's shape — status, content — so this fake surface answers the
                ;; way the real one does rather than in a shape of its own.
                (list 'call
                      (list 'id id)
                      (list 'name name)
                      (list 'result
                            (if body
                                (list 'result
                                      (list 'status 'ok)
                                      (list 'content (list (text-block ((cdr body) args)))))
                                (list 'result
                                      (list 'status 'error)
                                      (list 'content '())
                                      (list 'reason "no such tool")))))))
            calls)))))

;; registry.md §The call: a call is tagged and its fields are two-element lists, so `(name
;; terminal)` yields `terminal`.
(define (call-field c key)
  (let ((p (and (list? c) (assq key (filter pair? c)))))
    (cond ((not p) #f)
          ((and (pair? (cdr p)) (null? (cddr p))) (cadr p))
          ((pair? (cdr p)) (cdr p))
          (else (cdr p)))))

;; ---------------------------------------------------------------------------
;; Assembling a deployment
;; ---------------------------------------------------------------------------

(define (make-agent identity record)
  (list 'agent (list 'id identity) (list 'session record) (list 'role 'orchestrator)))

(define (open-record name)
  (session-open (id name) (producer 'acceptance)))

(define *temp-root* #f)

(define (make-temp-dir)
  "A fresh directory for one check. A fixed path would let two runs of this file interfere,
   and would leave the previous run's record behind to be resumed by accident.

   `set!` returns nothing in Guile, so it cannot be the value of an `or`; the path is bound
   first and assigned second."
  (if *temp-root*
      *temp-root*
      (let loop ((n 0))
        (let ((p (string-append "/tmp/eutopia-acceptance-"
                                (number->string (getpid))
                                "-" (number->string n))))
          (cond ((file-exists? p) (loop (+ n 1)))
                (else
                 (mkdir p)
                 (set! *temp-root* p)
                 p))))))

;; ---------------------------------------------------------------------------
;; The acceptance
;; ---------------------------------------------------------------------------

;; 1. One task, one tool call, one conclusion.
;;
;; This is the whole point of 0.1.0: a task arrives, the model asks for a tool, the tool runs,
;; the result goes back to the model, and the model concludes. Every component is exercised
;; and none of them is stubbed out except the two the architecture puts behind a seam.
(check-that "a task drives a tool call and reaches a conclusion"
  (let* ((record (open-record "task-1"))
         (box (make-recorder))
         (provider (make-provider box
                    (list (call-reply "c1" 'echo (list (cons 'text "hello")))
                          (text-reply "the tool said hello"))))
         (surface (make-surface
                   (list (cons 'echo (list (cons 'description "Echo the text back.")
                                           (cons 'parameters '(object (text string)))
                                           (cons 'execute (lambda (args)
                                                            (let ((p (assq 'text args)))
                                                              (and p (cdr p))))))))))
         (agent-entry (make-agent 'a1 record)))
    (agent-loop-configure! (list 'provider provider) (list 'tools surface) (list 'window 200000))
    (agent-loop-start agent-entry (task "echo hello"))
    (let ((step1 (agent-loop-step agent-entry))
          (step2 (agent-loop-step agent-entry)))
      (and (equal? step1 '(continue))
           (equal? (car step2) 'done)
           (equal? (cadr step2) '(concluded "the tool said hello"))))))

;; 1b. `agent-loop-run` is the same loop driven to the end.
;;
;; The step form answers `(done payload)`; the run form answers the payload, because a caller
;; asking for one call wants the result rather than a tag it must strip. A failure comes back
;; the same way -- the loop stopped on it, so the caller is told it, and the kind is unchanged
;; so it can branch rather than parse prose.
(check-that "one call drives a task to its conclusion"
  (let* ((record (open-record "task-1b"))
         (box (make-recorder))
         (provider (make-provider box
                    (list (call-reply "r1b" 'echo (list (cons 'text "hello")))
                          (text-reply "the tool said hello"))))
         (surface (make-surface
                   (list (cons 'echo (list (cons 'description "Echo the text back.")
                                           (cons 'parameters '(object (text string)))
                                           (cons 'execute (lambda (args)
                                                            (let ((p (assq 'text args)))
                                                              (and p (cdr p))))))))))
         (agent-entry (make-agent 'a1b record)))
    (agent-loop-configure! (list 'provider provider) (list 'tools surface) (list 'window 200000))
    (equal? (agent-loop-run agent-entry (task "echo hello"))
            '(concluded "the tool said hello"))))

(check-that "a run returns the failure the loop stopped on"
  (let* ((record (open-record "task-1c"))
         (provider (lambda (request) (make-failure 'rate-limited "slow down")))
         (agent-entry (make-agent 'a1c record)))
    (agent-loop-configure! (list 'provider provider))
    (equal? (agent-loop-run agent-entry (task "fail"))
            '(failed rate-limited))))

;; 1e. A declaration recorded for a session reaches the turn through a real `boot`.
;;
;; The join the component tests cannot reach: a session record says which scopes are active,
;; norma reads that record, and what it selects arrives in the turn the model is sent. The
;; root's principles are in the prompt and not repeated in the turn, because they are stable
;; enough to be cached and sending them twice would pay for them on every turn.
(check-that "a recorded declaration reaches the turn through a real boot"
  (let* ((root (make-temp-dir))
         (vocabulary (string-append root "/SCOPES.scm"))
         (principles (string-append root "/principles"))
         (state (string-append root "/state"))
         (document (string-append root "/instance.scm")))
    (call-with-output-file vocabulary
      (lambda (port)
        (write '(all "everywhere" (dev "development" (lang "languages"))) port)))
    (mkdir principles)
    (mkdir state)
    (call-with-output-file (string-append principles "/root.md")
      (lambda (port)
        (display "---\nscopes:\n  - all\nid: all.root\nlevel: must\n---\n\nROOT-PRINCIPLE\n" port)))
    (call-with-output-file (string-append principles "/lang.md")
      (lambda (port)
        (display "---\nscopes:\n  - all/dev/lang\nid: lang.test\nlevel: must\n---\n\nSCOPED-PRINCIPLE\n" port)))
    (setenv "NORMA_STATE_DIR" state)
    (setenv "NORMA_SCOPES" vocabulary)
    (setenv "NORMA_PRINCIPLES" principles)
    (set-scopes! (session-path "probe-task") '("all/dev/lang")
                 (read-vocabulary-file vocabulary))
    (call-with-output-file document
      (lambda (port)
        (write '(ipsitas
                (name "probe") (role executor)
                 (profile standard)
                 (patch (component (id llm)
                                   (config ((format scripted)
                                            (endpoint "https://example.invalid/v1")
                                            (model "scripted"))))))
               port)))
    (let* ((box (make-recorder))
           (bodies (lambda (request)
                     (map (lambda (message)
                            (string-join (map block-text (message-content message)) ""))
                          (cdr (assq 'messages request))))))
      (llm-register-format! 'scripted
        (lambda (request)
          (record! box request)
          (llm-message (list 'role 'assistant) (list 'content (list (text-block "done"))))))
      ((boot document) "probe-task")
      (let* ((request (car (recorded box)))
             (text (bodies request))
             (prompt (car text))
             (turn (last text)))
        (and (string-contains prompt "ROOT-PRINCIPLE")
             (not (string-contains prompt "SCOPED-PRINCIPLE"))
             (string-contains turn "SCOPED-PRINCIPLE")
             (not (string-contains turn "ROOT-PRINCIPLE")))))))

;; 1d. The prompt carries what does not change; the turn carries the rest.
;;
;; A prompt cache matches a prefix that runs from the first token through every earlier
;; message. The root's principles change only when the principles do, so they belong in the
;; prompt; the ones a declaration selects change with it, so they go after the messages, and
;; a restated scope rewrites the turn alone.
(check-that "the prompt carries the stable part and the turn carries the rest"
  (let* ((record (open-record "task-norma"))
         (box (make-recorder))
         (provider (make-provider box (list (text-reply "done"))))
         (agent-entry (make-agent 'an record)))
    (agent-loop-configure!
     (list 'provider provider)
     (list 'window 200000)
     (list 'prompt (lambda (entry task) "PROMPT-ROOT"))
     (list 'turn (lambda (entry task) "TURN-SCOPED")))
    (agent-loop-run agent-entry (task "work"))
    (let* ((request (car (recorded box)))
           (messages (cdr (assq 'messages request)))
           (roles (map message-role messages))
           (contents (map (lambda (m)
                            (string-join (map block-text (message-content m)) ""))
                          messages)))
      (and (eq? (car roles) 'system)
           (string=? (car contents) "PROMPT-ROOT")
           (eq? (last roles) 'user)
           (string=? (last contents) "TURN-SCOPED")
           (not (member "TURN-SCOPED" (drop-right contents 1)))))))

;; 2. The model is shown the tools the step admitted, and nothing else.
;;
;; A tool the step did not admit must not be described, or the model will call what it can
;; read about and the loop will refuse it -- a wasted turn that looks like the tool is broken.
(check-that "the model is offered exactly the schemas the surface admits"
  (let* ((record (open-record "task-2"))
         (box (make-recorder))
         (provider (make-provider box (list (text-reply "nothing to do"))))
         (surface (make-surface
                   (list (cons 'only (list (cons 'description "The only tool.")
                                           (cons 'parameters '(object))
                                           (cons 'execute (lambda (a) "x")))))))
         (agent-entry (make-agent 'a2 record)))
    (agent-loop-configure! (list 'provider provider) (list 'tools surface))
    (agent-loop-start agent-entry (task "do nothing"))
    (agent-loop-step agent-entry)
    (let* ((req (car (recorded box)))
           (offered (requests-tools req)))
      (and (= (length offered) 1)
           (equal? (let ((p (assq 'name (car offered)))) (cdr p)) 'only)))))

;; 3. A tool result reaches the model on the next call.
;;
;; The loop's job is to interpret calls and return their results; if the result never arrives
;; as a message, the model answers from nothing and the tool call was decoration.
(check-that "a tool's result is in the conversation the next model call receives"
  (let* ((record (open-record "task-3"))
         (box (make-recorder))
         (provider (make-provider box
                    (list (call-reply "c1" 'probe '())
                          (text-reply "seen"))))
         (surface (make-surface
                   (list (cons 'probe (list (cons 'description "Probe.")
                                            (cons 'parameters '(object))
                                            (cons 'execute (lambda (a) "the-probe-value")))))))
         (agent-entry (make-agent 'a3 record)))
    (agent-loop-configure! (list 'provider provider) (list 'tools surface))
    (agent-loop-start agent-entry (task "probe"))
    (agent-loop-step agent-entry)
    (agent-loop-step agent-entry)
    (let* ((second (cadr (recorded box)))
           (messages (requests-messages second))
           (tool-msgs (filter (lambda (m) (eq? (message-role m) 'tool)) messages)))
      (and (= (length tool-msgs) 1)
           (string-contains (message-text (car tool-msgs)) "the-probe-value")))))

;; 3b. The assistant turn that asked for the tool is in the conversation too.
;;
;; A provider refuses a `tool` message whose `tool_call_id` no earlier assistant message
;; declared. The reply carries its calls (agent.md §What the record holds), so the assistant
;; message must carry them as tool-call blocks, and the separate `tool-call` record entries
;; must not become messages of their own: one message per entry would send the call twice.
(check-that "the assistant turn carries the call the next model call answers"
  (let* ((record (open-record "task-3b"))
         (box (make-recorder))
         (provider (make-provider box
                    (list (call-reply "c1" 'probe '())
                          (text-reply "seen"))))
         (surface (make-surface
                   (list (cons 'probe (list (cons 'description "Probe.")
                                            (cons 'parameters '(object))
                                            (cons 'execute (lambda (a) "x")))))))
         (agent-entry (make-agent 'a3b record)))
    (agent-loop-configure! (list 'provider provider) (list 'tools surface))
    (agent-loop-start agent-entry (task "probe"))
    (agent-loop-step agent-entry)
    (agent-loop-step agent-entry)
    (let* ((second (cadr (recorded box)))
           (messages (requests-messages second))
           (roles (map message-role messages))
           (calls (filter-map block-tool-call (message-content (cadr messages))))
           (payload (and (pair? calls) (car calls)))
           (id (and payload (assq 'id payload)))
           (name (and payload (assq 'name payload))))
      ;; the conversation is the task, the assistant turn that asked, and the result — the
      ;; tool-call record entry is not a message of its own
      (and (equal? roles '(user assistant tool))
           (pair? calls)
           (equal? (cdr id) "c1")
           (equal? (cdr name) 'probe)))))

;; 4. Every turn is on the record: the task, what the model said, what the tool returned.
;;
;; This is what a resumed session reads back. A record that kept only the conclusion would
;; make the transcript unreconstructable, and a resumed run would answer as if nothing had
;; happened.
(check-that "the record holds the task, the assistant turn and the tool result"
  (let* ((record (open-record "task-4"))
         (box (make-recorder))
         (provider (make-provider box
                    (list (call-reply "c1" 'echo (list (cons 'text "recorded")))
                          (text-reply "done"))))
         (surface (make-surface
                   (list (cons 'echo (list (cons 'description "Echo.")
                                           (cons 'parameters '(object (text string)))
                                           (cons 'execute (lambda (a)
                                                            (let ((p (assq 'text a)))
                                                              (and p (cdr p))))))))))
         (agent-entry (make-agent 'a4 record)))
    (agent-loop-configure! (list 'provider provider) (list 'tools surface))
    (agent-loop-start agent-entry (task "echo recorded"))
    (agent-loop-step agent-entry)
    (agent-loop-step agent-entry)
    (let* ((entries (session-entries record))
           (kinds (map entry-kind-of entries)))
      (and (member 'reply kinds)
           (member 'tool-call kinds)
           (member 'tool-result kinds)
           ;; the tool entry carries what the tool produced
           (any (lambda (e)
                  (and (eq? (entry-kind-of e) 'tool-result)
                       (string-contains (format #f "~a" (entry-content-of e)) "recorded")))
                entries)))))

;; 5. A model that returns no tool call ends the run, and the loop made exactly one call.
;;
;; "The loop does not decide when to stop." A loop that kept going here would be counting
;; steps; one that stopped after a tool call would be ignoring the model's answer.
(check-that "a reply with no tool call concludes the run in one model call"
  (let* ((record (open-record "task-5"))
         (box (make-recorder))
         (provider (make-provider box (list (text-reply "already done"))))
         (agent-entry (make-agent 'a5 record)))
    (agent-loop-configure! (list 'provider provider))
    (agent-loop-start agent-entry (task "answer without tools"))
    (let ((step (agent-loop-step agent-entry)))
      (and (equal? (car step) 'done)
           (= (length (recorded box)) 1)))))

;; 6. A missing provider is reported, never dressed as a conclusion.
;;
;; The dangerous failure is the quiet one: a run that reports `done` with nothing behind it
;; looks exactly like a task that finished, and nothing downstream can tell the difference.
(check-that "a loop with no provider reports a failure, not a conclusion"
  (let* ((record (open-record "task-6"))
         (agent-entry (make-agent 'a6 record)))
    (agent-loop-configure!)
    (agent-loop-start agent-entry (task "no model"))
    (let ((step (agent-loop-step agent-entry)))
      (and (equal? (car step) 'done)
           (equal? (cadr step) '(failed no-provider))))))

;; 7. A provider failure is reported as its kind, not as a conclusion.
;;
;; model.md: "An error is one of a closed set — refused, rate-limited, context-too-long,
;; transport failure — never a provider's prose passed through." A provider reports a
;; failure as a value; the loop passes the kind through unchanged, so a caller can branch on
;; it rather than parse a message.
(check-that "a provider failure ends the run as that failure"
  (let* ((record (open-record "task-7"))
         (provider (lambda (request) (make-failure 'rate-limited "slow down")))
         (agent-entry (make-agent 'a7 record)))
    (agent-loop-configure! (list 'provider provider))
    (agent-loop-start agent-entry (task "fail"))
    (let ((step (agent-loop-step agent-entry)))
      (and (equal? (car step) 'done)
           (let ((c (cadr step)))
             (and (eq? (car c) 'failed) (eq? (cadr c) 'rate-limited)))))))

;; ---------------------------------------------------------------------------
;; 8. A run that stops mid-task resumes from the record on disk.
;;
;; The point of writing every turn is this: a task can be picked up by a process that never
;; saw the beginning of it. The test does exactly what a restart does -- store the record,
;; read it back into a new record object, and continue with a fresh agent -- so it fails if
;; anything the conversation needs lives only in the loop's memory.
(check-that "a run resumes from the record on disk and finishes the task"
  (let* ((file (string-append (make-temp-dir) "/session.scm"))
         (surface (make-surface
                   (list (cons 'echo (list (cons 'description "Echo.")
                                           (cons 'parameters '(object (text string)))
                                           (cons 'execute (lambda (args)
                                                            (let ((p (assq 'text args)))
                                                              (and p (cdr p))))))))))
         ;; First process: the task arrives, the model asks for a tool, then it stops.
         (first-record (open-record "task-8"))
         (first-box (make-recorder))
         (first-provider (make-provider
                          first-box
                          (list (call-reply "c1" 'echo (list (cons 'text "from the first run"))))))
         (first-agent (make-agent 'a8 first-record)))
    (agent-loop-configure! (list 'provider first-provider) (list 'tools surface))
    (agent-loop-start first-agent (task "echo something, then continue later"))
    (let ((step (agent-loop-step first-agent)))
      (session-store first-record (path file))
      ;; Second process: nothing of the first one survives except the file.
      (let* ((second-record (session-load (path file)))
             (second-box (make-recorder))
             (second-provider (make-provider second-box
                                (list (text-reply "finished after restart"))))
             (second-agent (make-agent 'a8 second-record)))
        (agent-loop-configure! (list 'provider second-provider) (list 'tools surface))
        (agent-loop-start second-agent (task "echo something, then continue later"))
        (let* ((step2 (agent-loop-step second-agent))
               (sent (requests-messages (car (recorded second-box))))
               (kinds (map entry-kind-of (session-entries second-record))))
          (if (file-exists? file) (delete-file file))
          (and (equal? step '(continue))
               (equal? (car step2) 'done)
               (equal? (cadr step2) '(concluded "finished after restart"))
               (member 'tool-result kinds)
               (member 'task kinds)
               (any (lambda (m)
                      (and (eq? (message-role m) 'tool)
                           (string-contains (message-text m) "from the first run")))
                    sent)))))))

;; PLAN.md §0.1.0, acceptance 1: "One command completes a task that needs several
;; tool calls."
;;
;; The first check drives one tool call and a conclusion, which is the loop working — not
;; this condition. This one needs the task to *require* several calls: the model asks for a
;; tool, gets its result, asks again from what it learned, and only then concludes. Each
;; answer is visible in the next request, so a loop that dropped a tool result or concluded
;; after the first call would fail here rather than pass quietly.
(check-that "a task that needs several tool calls runs to a conclusion"
  (let* ((record (open-record "task-many"))
         (box (make-recorder))
         (provider (make-provider box
                    (list (call-reply "m1" 'echo (list (cons 'text "first")))
                          (call-reply "m2" 'echo (list (cons 'text "second")))
                          (call-reply "m3" 'echo (list (cons 'text "third")))
                          (text-reply "three calls, one conclusion"))))
         (surface (make-surface
                   (list (cons 'echo (list (cons 'description "Echo the text back.")
                                           (cons 'parameters '(object (text string)))
                                           (cons 'execute (lambda (args)
                                                            (let ((p (assq 'text args)))
                                                              (and p (cdr p))))))))))
         (agent-entry (make-agent 'a-many record)))
    (agent-loop-configure! (list 'provider provider) (list 'tools surface) (list 'window 200000))
    (agent-loop-start agent-entry (task "say three things, one at a time"))
    (let* ((steps (let loop ((n 0) (acc '()))
                    (if (> n 10)
                        (reverse acc)
                        (let* ((s (agent-loop-step agent-entry))
                               (next (cons s acc)))
                          (if (eq? (car s) 'continue)
                              (loop (+ n 1) next)
                              (reverse next))))))
           ;; The loop accumulates newest first, so reversed the steps read oldest first and
           ;; the run's last step is the last element.
           (last-step (car (reverse steps)))
           (calls (length (filter (lambda (r) (assq 'tools r)) (recorded box))))
           (tool-results (filter (lambda (e) (eq? (entry-kind-of e) 'tool-result))
                                 (session-entries record))))
      (and (eq? (car last-step) 'done)
           (equal? (cadr last-step) '(concluded "three calls, one conclusion"))
           ;; Three model turns each asked for a tool, and three results came back. The
           ;; fourth request is the one that concluded without asking.
           (>= calls 3)
           (>= (length tool-results) 3)
           (equal? (length (recorded box)) 4)))))

;; ---------------------------------------------------------------------------
;; The result
;; ---------------------------------------------------------------------------

;; ---------------------------------------------------------------------------
;; 1e. The run's event sink, observed by behaviour.
;;
;; agent.md: the loop hands the run's bound sink what the format produced, and supplies nothing
;; when nothing is bound. What is observable at this layer is therefore behaviour, not the shape
;; of llm-call's request: llm-call always carries an on-event field, because its retry rule needs
;; to observe whether a call produced output.
;;
;; make-temp-dir returns one root for the whole file, so each probe takes its own directory
;; beneath it. Two probes sharing a root would have the second boot resume the first's record.
;; ---------------------------------------------------------------------------

(define *sink-probe-n* 0)

(define (sink-probe-document)
  (set! *sink-probe-n* (+ 1 *sink-probe-n*))
  (let* ((root (string-append (make-temp-dir) "/sink" (number->string *sink-probe-n*)))
         (vocabulary (string-append root "/SCOPES.scm"))
         (principles (string-append root "/principles"))
         (state (string-append root "/state"))
         (document (string-append root "/instance.scm")))
    (mkdir root)
    (mkdir principles)
    (mkdir state)
    (call-with-output-file vocabulary
      (lambda (port) (write '(all "everywhere" (dev "development")) port)))
    (call-with-output-file (string-append principles "/root.md")
      (lambda (port)
        (display "---\nscopes:\n  - all\nid: all.root\nlevel: must\n---\n\nROOT-PRINCIPLE\n" port)))
    (setenv "NORMA_STATE_DIR" state)
    (setenv "NORMA_SCOPES" vocabulary)
    (setenv "NORMA_PRINCIPLES" principles)
    (call-with-output-file document
      (lambda (port)
        (write '(ipsitas
                (name "probe") (role executor)
                 (profile standard)
                 (patch (component (id llm)
                                   (config ((format scripted)
                                            (endpoint "https://example.invalid/v1")
                                            (model "scripted"))))))
               port)))
    document))

;; llm-call ends every call by emitting the terminating event, so the sink sees the text pieces
;; and then (event . done). A sink that closed the surface on the last text piece would close one
;; event too early.
(check-that "a bound sink receives the text pieces and then the terminating event"
  (let ((document (sink-probe-document))
        (seen '()))
    (llm-register-format! 'scripted
      (lambda (request)
        (let ((emit (assq 'on-event request)))
          (when emit ((cdr emit) (list 'text "Hel")))
          (when emit ((cdr emit) (list 'text "lo"))))
        (llm-message (list 'role 'assistant) (list 'content (list (text-block "done"))))))
    (parameterize ((current-event-sink (lambda (event) (set! seen (cons event seen)))))
      ((boot document) "probe-task"))
    (equal? (reverse seen) (quote ((text "Hel") (text "lo") ((event . done)))))))

;; A format that emits while nothing is bound must not fail: the model layer's default handler
;; swallows what it is given, so a deployment that shows nothing is the ordinary case rather than
;; a broken one.
(check-that "an unbound run finishes even though the format emitted"
  (let ((document (sink-probe-document))
        (emitted? #f))
    (llm-register-format! 'scripted
      (lambda (request)
        (let ((emit (assq 'on-event request)))
          (when emit (set! emitted? #t) ((cdr emit) (list 'text "Hel"))))
        (llm-message (list 'role 'assistant) (list 'content (list (text-block "done"))))))
    (let ((answer ((boot document) "probe-task")))
      (and emitted?
           (not (and (pair? answer) (eq? (car answer) 'failed)))))))

;; Usage accounting: the provider reports, the session records (model.md §Usage,
;; session.md §Record entries).
;;
;; A `usage` event from the provider is written into the record as a `usage` entry. It is
;; bookkeeping rather than conversation — the counts are kept whether or not a stream is
;; listening, because the record is what a later reader sums.
(check-that "a usage event from the provider is written into the record"
  (let* ((record (open-record "task-usage"))
         (box (make-recorder))
         (provider (lambda (request)
                     (record! box request)
                     (let ((emit (assq 'on-event request)))
                       (when emit
                         ((cdr emit) (llm-usage (prompt 1200) (completion 340)
                                                (cache-read 900)))))
                     (text-reply "done")))
         (agent-entry (make-agent 'a-usage record)))
    (agent-loop-configure! (list 'provider provider))
    (agent-loop-start agent-entry (task "say done"))
    (agent-loop-step agent-entry)
    (let* ((usages (filter (lambda (e) (eq? (entry-kind-of e) 'usage))
                           (session-entries record)))
           (content (and (pair? usages) (entry-content-of (car usages)))))
      (and (= (length usages) 1)
           (equal? (assq-ref content 'prompt) 1200)
           (equal? (assq-ref content 'completion) 340)
           (equal? (assq-ref content 'cache-read) 900)))))

;; A provider that reports no cache count writes no `cache-read` — not zero. A zero would
;; claim the provider counted zero cached tokens, which is a different fact from the provider
;; not counting them (model.md §Usage).
(check-that "a usage entry carries cache-read only when the provider reported one"
  (let* ((record (open-record "task-usage-nocache"))
         (box (make-recorder))
         (provider (lambda (request)
                     (record! box request)
                     (let ((emit (assq 'on-event request)))
                       (when emit
                         ((cdr emit) (llm-usage (prompt 800) (completion 120)))))
                     (text-reply "done")))
         (agent-entry (make-agent 'a-nocache record)))
    (agent-loop-configure! (list 'provider provider))
    (agent-loop-start agent-entry (task "say done"))
    (agent-loop-step agent-entry)
    (let* ((usages (filter (lambda (e) (eq? (entry-kind-of e) 'usage))
                           (session-entries record)))
           (content (and (pair? usages) (entry-content-of (car usages)))))
      (and (= (length usages) 1)
           (equal? (assq-ref content 'prompt) 800)
           (not (assq 'cache-read content))))))

;; Usage accounting: the provider's number, carried through (model.md §Usage).
;;
;; `cache-read` is present only when the provider reported one. A provider that says nothing
;; about the cache answers a usage event with no `cache-read` at all — a zero would claim the
;; provider counted zero cached tokens, which is a different fact from the provider not
;; counting them.
(check-that "a usage event carries cache-read when the provider reported one"
  (equal? (llm-usage (prompt 1200) (completion 340) (cache-read 900))
          '((event . usage) (prompt . 1200) (completion . 340) (cache-read . 900))))

(check-that "a usage event omits cache-read when the provider reported none"
  (let ((usage (llm-usage (prompt 1200) (completion 340))))
    (and (assq 'prompt usage)
         (assq 'completion usage)
         ;; no `cache-read` key at all — not `#f`, not 0
         (not (assq 'cache-read usage)))))


(format #t "~%passed: ~a  failed: ~a~%" *passed* *failed*)
(when (getenv "EUTOPIA_ACCEPTANCE_VERBOSE")
  (format #t "~a~%" *last-backtrace*))
(exit (if (zero? *failed*) 0 1))
