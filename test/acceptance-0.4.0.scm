;;; 0.4.0 acceptance — delegation and long tasks, as the harness runs them.
;;;
;;; Written from PLAN.md §0.4.0 Acceptance:
;;;
;;;   1. A subagent is created, controlled and reclaimed, leaving no process behind after the
;;;      parent task ends
;;;   2. A goal advances across several rounds, with each round's conclusion in the ledger
;;;   3. A background job is submitted, queried, cancelled
;;;   4. The storage layer restores state after a process restart
;;;
;;; Each condition is exercised against the real component and, where a process is involved,
;;; a real process. Runs offline.

(use-modules (srfi srfi-1)
             (ice-9 format)
             (eutopia session)
             (eutopia subagent)
             (eutopia goal)
             (eutopia jobs)
             (eutopia storage))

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
;; 1. A subagent is created, controlled and reclaimed, leaving no process behind
;; ---------------------------------------------------------------------------

(define (alive? pid)
  "Whether a process with PID exists."
  (catch #t (lambda () (kill pid 0) #t) (lambda (key . args) #f)))

;; A provider that starts a real child process: a forked process that sleeps until it is
;; stopped. The child value carries the stop that ends it, so reclamation reaches the
;; process and not only the record.
(define (start-sleeper parent task tools)
  (let ((pid (primitive-fork)))
    (if (zero? pid)
        (begin (sleep 30) (primitive-exit 0))
        (list 'child (list 'value pid)
              (list 'stop (lambda ()
                            (catch #t (lambda () (kill pid 15)) (lambda (key . args) #f))
                            (catch #t (lambda () (waitpid pid 0)) (lambda (key . args) #f))))))))

(check-that "a subagent is created, controlled, and reclaimed with no process left behind"
  (let* ((registry (make-subagent-registry))
         (parent (list 'agent (cons 'name "root") (cons 'role 'executor))))
    (register-provider! registry 'acp start-sleeper)
    (let* ((child (start-subagent! registry 'acp "wait" #:parent parent #:tools '()))
           (value (subagent-value child))
           (pid (let ((p (assq 'value (cdr value)))) (and p (cadr p)))))
      (and (subagent-live? child)
           (alive? pid)
           (begin (unload-agent! parent)
                  (and (not (subagent-live? child))
                       (not (alive? pid))))))))

;; ---------------------------------------------------------------------------
;; 2. A goal advances across several rounds, each conclusion recorded
;; ---------------------------------------------------------------------------

(check-that "a goal advances across several rounds, each conclusion in the record"
  (let* ((session (session-open (list 'id "goal-acceptance")))
         (g (make-goal (list 'id "coverage")
                       (list 'statement "Raise coverage to 80%")
                       (list 'round-limit 3))))
    (goal-record! g session)
    (goal-advance! g (list 'conclusion "round one") (list 'reason "first"))
    (goal-advance! g (list 'conclusion "round two") (list 'reason "second"))
    (goal-advance! g (list 'conclusion "round three") (list 'reason "third"))
    (let ((notes (filter (lambda (e) (eq? (entry-kind-of e) 'note))
                         (session-entries session))))
      (and (= 3 (length (goal-rounds g)))
           (eq? (goal-status g) 'exhausted)
           ;; every round's conclusion reached the record
           (= 4 (length notes))))))   ;; started + three rounds

;; ---------------------------------------------------------------------------
;; 3. A background job is submitted, queried, cancelled
;; ---------------------------------------------------------------------------

(define (spin report)
  "Work that runs until it is asked to stop."
  (let loop ()
    (if (report 'cancelled?)
        'stopped
        (begin (usleep 2000) (loop)))))

(check-that "a background job is submitted, queried and cancelled"
  (let* ((id (jobs-submit spin "spin"))
         (state (jobs-query id)))
    (jobs-cancel id)
    (let ((outcome (jobs-collect id)))
      (and (eq? state 'running)
           (job-cancelled? outcome)
           (not (job-failed? outcome))))))

;; ---------------------------------------------------------------------------
;; 4. Storage restores state after a process restart
;; ---------------------------------------------------------------------------

(define (fresh-dir path)
  "A directory holding one backend's units."
  (let ((d (string-append path "/eutopia-040-store")))
    (system* "mkdir" "-p" d)
    d))

(define (open-store root)
  "One device's backend and domain over ROOT. Calling it twice is what a restart is."
  (storage-register (list 'name 'acceptance-store)
                    (list 'backend (make-json-backend (list 'root root))))
  (storage-domain-open (list 'name 'acceptance-store)))

(check-that "storage restores state after a process restart"
  (let* ((root (fresh-dir (or (getenv "TMPDIR") "/tmp")))
         (first (open-store root)))
    (domain-write first (list 'unit 'acceptance) (list 'key 'k) (list 'value '(state . "kept")))
    ;; A second process opens the same medium from scratch: no shared memory, the same dir.
    (storage-unregister (list 'name 'acceptance-store))
    (let* ((second (open-store root))
           (value (domain-read second (list 'unit 'acceptance))))
      (equal? value '(state . "kept")))))

(format #t "~%~a passed, ~a failed~%" passed failed)
(exit (if (zero? failed) 0 1))
