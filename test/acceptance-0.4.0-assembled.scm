;;; 0.4.0 acceptance, assembled — the conditions through an instance document.
;;;
;;; docs/acceptance-0.4.0.md records the conditions and their component-level evidence.
;;; This file drives the same conditions through `assembly-load`: one document names the
;;; components, the kernel activates them in dependency order, and the conditions run
;;; against the services the instance published.
;;;
;;; Runs offline: the model is the scripted format the 0.1.0 acceptance already uses.
;;; The subagent condition runs last because it stops the instance.

(use-modules (srfi srfi-1)
             (ice-9 format)
             (eutopia session)
             (eutopia service)
             (eutopia cordis)
             (eutopia llm)
             (eutopia assembly))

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

(define (field alist key)
  (let ((p (and (list? alist) (assq key (filter pair? alist)))))
    (and p (cadr p))))

;; The model: answers every request at once. A child's loop concludes with this text.
(define (scripted-format request)
  (llm-message (list 'role 'assistant)
               (list 'content (list (text-block "the child answered")))))

(llm-register-format! 'scripted scripted-format)

;; One document: the 0.4.0 set, with the dependency edges the kernel orders it by.
(define document-text
  (string-append
   "(eutopia\n"
   "  (instance (name \"acceptance-0.4.0\") (role executor))\n"
   "  (components\n"
   "    (component (id session) (name eutopia-session) (version \"0.1.0\"))\n"
   "    (component (id llm) (name eutopia-llm) (version \"0.2.0\")\n"
   "      (config ((format scripted) (model \"scripted-model\")\n"
   "               (endpoint \"memory://\") (window 200000))))\n"
   "    (component (id agent) (name eutopia-agent) (version \"0.1.0\")\n"
   "      (inject session))\n"
   "    (component (id loop) (name eutopia-agent-loop) (version \"0.2.0\")\n"
   "      (inject agent llm session))\n"
   "    (component (id tools) (name eutopia-tools) (version \"0.1.1\"))\n"
   "    (component (id subagent) (name eutopia-subagent) (version \"0.1.0\")\n"
   "      (inject agent loop))\n"
   "    (component (id goal) (name eutopia-goal) (version \"0.1.0\"))\n"
   "    (component (id jobs) (name eutopia-jobs) (version \"0.1.0\"))\n"
   "    (component (id storage) (name eutopia-storage) (version \"0.1.0\"))\n"
   "    (component (id spill) (name eutopia-spill) (version \"0.1.0\"))\n"
   "    (component (id attachment) (name eutopia-attachment) (version \"0.1.0\"))\n"
   "    (component (id workspace) (name eutopia-workspace) (version \"0.1.0\"))))\n"
   ")\n"))

(define document-path
  (string-append (or (getenv "TMPDIR") "/tmp") "/eutopia-acceptance-0.4.0-assembled.scm"))

(call-with-output-file document-path
  (lambda (port) (display document-text port)))

;; ---------------------------------------------------------------------------
;; One instance, assembled from the document
;; ---------------------------------------------------------------------------

(define instance (assembly-load (list 'path document-path)))
(define root (assembly-instance-root instance))

(define (svc key) (ctx-ref root key))

;; The loop assembled without a caller to configure it: a deployment wires the model
;; service's call into it (program.md), exactly as boot does.
((service-ref (svc 'eutopia-agent-loop) 'configure!)
 (list 'provider ((service-ref (svc 'eutopia-llm) 'provider)))
 (list 'window ((service-ref (svc 'eutopia-llm) 'window)))
 (list 'tools ((service-ref (svc 'eutopia-tools) 'surface) 'all)))

;; ---------------------------------------------------------------------------
;; 2 — A goal advances across several rounds, each conclusion in the record
;; ---------------------------------------------------------------------------

(check-that "an assembled harness records a goal's rounds in its session"
  (let* ((session ((service-ref (svc 'eutopia-session) 'open) (list 'id "goal")))
         (goal-svc (svc 'eutopia-goal)))
    (let ((g ((service-ref goal-svc 'make)
              (list 'id "coverage") (list 'statement "Raise coverage to 80%")
              (list 'round-limit 3))))
      ((service-ref goal-svc 'record!) g session)
      ((service-ref goal-svc 'advance!) g (list 'conclusion "one") (list 'reason "first"))
      ((service-ref goal-svc 'advance!) g (list 'conclusion "two") (list 'reason "second"))
      (and (eq? ((service-ref goal-svc 'status) g) 'active)
           (= 2 (length ((service-ref goal-svc 'rounds) g)))))))

;; ---------------------------------------------------------------------------
;; 3 — A background job is submitted, queried, cancelled
;; ---------------------------------------------------------------------------

(check-that "an assembled harness submits, queries and cancels a job"
  (let* ((jobs (svc 'eutopia-jobs))
         (spin (lambda (report)
                 (let loop ()
                   (if (report 'cancelled?) 'stopped (begin (usleep 2000) (loop))))))
         (id ((service-ref jobs 'submit) spin "spin"))
         (state ((service-ref jobs 'query) id)))
    ((service-ref jobs 'cancel) id)
    (let ((outcome ((service-ref jobs 'collect) id)))
      (and (eq? state 'running)
           ((service-ref jobs 'cancelled?) outcome)
           (not ((service-ref jobs 'failed?) outcome))))))

;; ---------------------------------------------------------------------------
;; 4 — The storage layer restores state after a process restart
;; ---------------------------------------------------------------------------

(check-that "an assembled harness restores storage state after a restart"
  (let* ((storage (svc 'eutopia-storage))
         (mod (resolve-module '(eutopia storage)))
         (json (module-ref mod 'make-json-backend))
         (write* (module-ref mod 'domain-write))
         (read* (module-ref mod 'domain-read))
         (root-dir (string-append (or (getenv "TMPDIR") "/tmp")
                                  "/eutopia-040-assembled-store")))
    (system* "mkdir" "-p" root-dir)
    ((service-ref storage 'register) (list 'name 'assembled)
     (list 'backend (json (list 'root root-dir))))
    (let* ((domain ((service-ref storage 'domain-open) (list 'name 'assembled))))
      (write* domain (list 'unit 'a) (list 'key 'k) (list 'value '(kept . "yes")))
      ((service-ref storage 'unregister) (list 'name 'assembled))
      ;; A second backend over the same directory: no shared memory, the same medium.
      ((service-ref storage 'register) (list 'name 'assembled)
       (list 'backend (json (list 'root root-dir))))
      (let ((other ((service-ref storage 'domain-open) (list 'name 'assembled))))
        (equal? (read* other (list 'unit 'a)) '(kept . "yes"))))))

;; ---------------------------------------------------------------------------
;; 1 — A subagent is created, controlled and reclaimed, leaving no process behind.
;;     Last: stopping the instance is part of the assertion, and it unloads everything.
;; ---------------------------------------------------------------------------

(check-that "an assembled harness delegates to a child and reclaims it on unload"
  (let* ((subagent (svc 'eutopia-subagent))
         (parent ((service-ref (svc 'eutopia-session) 'open) (list 'id "acceptance")))
         (child ((service-ref subagent 'start) 'spawn "say hi"
                 #:session parent #:tools '()))
         (result ((service-ref subagent 'await) child)))
    (and (equal? (field result 'answer) "the child answered")
         ((service-ref subagent 'live?) child)
         (begin (assembly-stop instance)
                (not ((service-ref subagent 'live?) child))))))

(format #t "~%~a passed, ~a failed~%" passed failed)
(exit (if (zero? failed) 0 1))
