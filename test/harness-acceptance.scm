;;; Harness acceptance — the product assembled from a profile, driven by a model.
;;;
;;; The release profiling the deployment starts from is `(profile standard)`: base, core,
;;; improvement, tools, long-task. This suite writes that document (patching the model
;;; entry with a scripted format), boots it with `program`'s `boot`, and runs tasks whose
;;; model script calls a tool, then delegates to a child, then answers. Nothing here is
;;; stubbed: the loop, the tool registry, the tool components, the subagent provider and the
;;; child loop are the shipped ones.
;;;
;;; The format is scripted so the run costs no key, no network and no money.

(use-modules (srfi srfi-1)
             (ice-9 format))

(add-to-load-path "../eutopia/src")
(add-to-load-path "../eutopia-cordis/src")
(add-to-load-path "../eutopia-cli/src")
(add-to-load-path "../eutopia-tools/src")
(add-to-load-path "../eutopia-delegation/src")
(add-to-load-path "../eutopia-agency/src")
(add-to-load-path "../eutopia-execution/src")
(add-to-load-path "../eutopia-storage/src")
(add-to-load-path "../eutopia-protocol/src")
(add-to-load-path "../eutopia-security/src")
(add-to-load-path "../astra-norma/src")
(add-to-load-path "../eutopia-rsi/src")

(use-modules (eutopia service)
             (eutopia cordis)
             (eutopia assembly)
             (eutopia llm)
             (eutopia agent)
             (eutopia agent-loop)
             (eutopia session)
             (eutopia program))

(define passed 0)
(define failed 0)

(define (check name thunk)
  (let ((result (catch #t thunk (lambda (key . args) (cons 'error (cons key args))))))
    (cond ((eq? result #t)
           (set! passed (+ passed 1))
           (format #t "ok   ~a~%" name))
          (else
           (set! failed (+ failed 1))
           (format #t "FAIL ~a~%" name)
           (unless (eq? result #f)
             (format #t "     ~a~%" result))))))

(define-syntax check-that
  (syntax-rules ()
    ((_ name expr) (check name (lambda () expr)))))

;; ---------------------------------------------------------------------------
;; The document: the standard profile, with the model entry patched to the scripted format
;; ---------------------------------------------------------------------------

(define document-path
  (string-append (or (getenv "TMPDIR") "/tmp") "/eutopia-harness-acceptance.scm"))

(call-with-output-file document-path
  (lambda (port)
    (display "(eutopia\n" port)
    (display "  (instance (name \"harness-acceptance\") (role executor))\n" port)
    (display "  (profile standard)\n" port)
    (display "  (patch\n" port)
    (display "    (component (id llm)\n" port)
    (display "      (config ((format harness-scripted) (model \"scripted-model\")\n" port)
    (display "               (endpoint \"memory://\") (window 200000))))))\n" port)))

;; ---------------------------------------------------------------------------
;; The scripted model: a tool call, then a delegation, then the answer
;; ---------------------------------------------------------------------------

(define (message-text m)
  (let ((blocks (message-content m)))
    (and (list? blocks)
         (let find ((bs blocks))
           (cond ((null? bs) #f)
                 ((eq? (block-kind (car bs)) 'text) (block-payload (car bs)))
                 (else (find (cdr bs))))))))

(define (task-text messages)
  "The text of the first user message: the task the run was given."
  (let ((first-user (find (lambda (m) (eq? (message-role m) 'user)) messages)))
    (and first-user (message-text first-user))))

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

(define (call-tool name arguments)
  (llm-message (list 'role 'assistant)
               (list 'content
                     (list (tool-call-block
                            (list 'id "call-1")
                            (list 'name name)
                            (list 'arguments arguments))))))

(define (say text)
  (llm-message (list 'role 'assistant)
               (list 'content (list (text-block text)))))

(define (harness-scripted-format request)
  (let* ((messages (or (assq-ref request 'messages) '()))
         (task (or (task-text messages) ""))
         (answer (tool-answer-of messages)))
    (cond
     ((string=? task "say hi")
      ;; A child's task: the child is the only one whose first user message is this.
      (say "child answered"))
     (answer (say (string-append "got: " answer)))
     ((string-contains task "delegate")
      (call-tool 'subagent (list (cons 'provider "spawn") (cons 'task "say hi"))))
     ((string-contains task "echo")
      (call-tool 'terminal (list (cons 'command "echo harness-marker"))))
     (else (say "plain answer")))))

;; ---------------------------------------------------------------------------
;; The run
;; ---------------------------------------------------------------------------

(llm-register-format! 'harness-scripted harness-scripted-format)

(define run (boot document-path))

(check-that "a task through the standard profile runs a tool in a real process and answers"
  (let ((answer (run "echo something")))
    (and (string? answer)
         (string-contains answer "harness-marker")
         #t)))

(check-that "a task through the standard profile delegates to a child and reads its answer"
  (let ((answer (run "delegate this work")))
    (and (string? answer)
         (string-contains answer "child answered")
         #t)))

(format #t "~%~a passed, ~a failed~%" passed failed)
(exit (if (zero? failed) 0 1))
