;;; Sandbox acceptance — the assembled harness confines a terminal command.
;;;
;;; The condition is PLAN.md §0.1.0: "The sandbox refuses a write outside the working
;;; directory". It is proved here through the assembled product: a document naming
;;; (profile standard), a scripted model that asks for the terminal tool, and a real child
;;; process under bwrap. A write inside the workspace succeeds; a write outside it is
;;; refused by the kernel, and the file is not created.
;;;
;;; This is the join the component suites cannot see: the tool resolves a policy, the
;;; sandbox establishes it, and the confinement reaches the process.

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
(add-to-load-path "../eutopia-context/src")

(use-modules (srfi srfi-1)
             (ice-9 format)
             (eutopia llm)
             (eutopia agent)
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
           (unless (eq? result #f) (format #t "     ~a~%" result))))))

(define-syntax check-that
  (syntax-rules ()
    ((_ name expr) (check name (lambda () expr)))))

;; ---------------------------------------------------------------------------
;; The workspace and the document
;; ---------------------------------------------------------------------------

(define workspace
  (let ((d (string-append (or (getenv "TMPDIR") "/tmp") "/eutopia-sandbox-acceptance")))
    (if (not (file-exists? d)) (mkdir d))
    d))

;; The command the scripted model asks for in the current run.
(define pending-command "")

(define (tool-answer-of messages)
  "The text a tool result carries, or #f when no tool has answered yet."
  (let ((msg (find (lambda (m) (eq? (message-role m) 'tool)) messages)))
    (and msg
         (let ((blocks (message-content msg)))
           (and (list? blocks)
                (let find ((bs blocks))
                  (cond ((null? bs) #f)
                        ((eq? (block-kind (car bs)) 'tool-result)
                         (let ((p (assq 'content (block-payload (car bs)))))
                           (and p (cdr p))))
                        (else (find (cdr bs))))))))))

(llm-register-format! 'sandbox-scripted
  (lambda (request)
    (let ((answered (tool-answer-of (assq-ref request 'messages))))
      (if answered
          (llm-message (list 'role 'assistant)
                       (list 'content (list (text-block answered))))
          (llm-message (list 'role 'assistant)
                       (list 'content (list (tool-call-block
                                             (list 'id "call-1")
                                             (list 'name 'terminal)
                                             (list 'arguments
                                                   (list (cons 'command pending-command)))))))))))

(define (round-trip command)
  "Run one task that asks the terminal tool for COMMAND and return the tool's answer text.
   The workspace is the one the document's tool-terminal row configures."
  (set! pending-command command)
  (let ((doc (string-append workspace "/instance.scm")))
    (call-with-output-file doc
      (lambda (port)
        (display (string-append
                  "(eutopia\n"
                  "  (instance (name \"sandbox-acceptance\") (role executor))\n"
                  "  (profile standard)\n"
                  "  (patch\n"
                  "    (component (id llm)\n"
                  "      (config ((format sandbox-scripted) (model \"scripted-model\")\n"
                  "               (endpoint \"memory://\") (window 200000))))\n"
                  "    (component (id tool-terminal)\n"
                  "      (config ((workspace \"" workspace "\"))))))\n")
                 port)))
    ((boot doc) command)))

;; ---------------------------------------------------------------------------
;; The conditions
;; ---------------------------------------------------------------------------

(check-that "a write inside the workspace succeeds through the assembled terminal"
  (let* ((inside (string-append workspace "/inside-ok.txt"))
         (answer (round-trip (string-append "printf marker > " inside " && cat " inside))))
    (and (file-exists? inside)
         (string-contains answer "marker")
         #t)))

(check-that "a write outside the workspace is refused by the sandbox through the assembled terminal"
  (let* ((outside (string-append (or (getenv "HOME") "/tmp") "/eutopia-sandbox-outside.txt"))
         (_ (system* "rm" "-f" outside))
         ;; The command reports the status of the redirection, so stdout carries the
         ;; verdict and the file's absence is the other half of the evidence.
         (answer (round-trip (string-append "printf leaked > " outside "; echo rc=$?"))))
    (and (not (file-exists? outside))
         (string-contains answer "rc=1")
         #t)))

(format #t "~%~a passed, ~a failed~%" passed failed)
(exit (if (zero? failed) 0 1))
