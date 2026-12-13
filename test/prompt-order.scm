;;; prompt-order.scm — a section's position is a cache decision, so it is asserted.
;;;
;;; agent.md §The prompt assembler: "position orders the prompt". The prompt is a cache
;;; prefix: everything before the first per-turn change is reused. Two properties follow, and
;;; the third follows from restating a declaration being a non-event.
;;;
;;; Run:  guix shell -D -f guix.scm -- guile -L src test/prompt-order.scm

(use-modules (srfi srfi-1)
             (ice-9 format)
             (eutopia system-prompt))

(define passed 0)
(define failed 0)

(define (check name ok)
  (if ok
      (begin (set! passed (+ passed 1))
             (format #t "ok   ~a~%" name))
      (begin (set! failed (+ failed 1))
             (format #t "FAIL ~a~%" name))))

;;; A check that raises fails its own line, not the run.
(define (expect name thunk)
  (let ((outcome (catch #t thunk (lambda (k . a) #f))))
    (check name (eq? outcome #t))))

;;; One load, one prompt: the sections live in the load, so this test has its own.
(define service (system-prompt-service (vector '())))
(define (part key) (cdr (assq key (cdr service))))
(define contribute! (part 'section))
(define (sections) (part 'sections))
(define (assemble) (part 'assemble))

(define (names)
  (map (lambda (section) (cadr (assq 'name (cdr section)))) (sections)))

(define (text-of name)
  (let ((section (find (lambda (s) (eq? (cadr (assq 'name (cdr s))) name)) (sections))))
    (and section (cadr (assq 'text (cdr section))))))

;;; --- least volatile first -------------------------------------------------
;;; Added out of order on purpose: the prompt must come out ordered anyway.
(expect "sections appear in position order, whatever order they were added"
        (lambda ()
          (contribute! (name 'task) (position 90) (text "the task"))
          (contribute! (name 'environment) (position 10) (text "the environment"))
          (contribute! (name 'principles) (position 30) (text "the principles"))
          (equal? (names) '(environment principles task))))

(expect "a position tie is broken by name, so the same set assembles the same way twice"
        (lambda ()
          (contribute! (name 'zeta) (position 30) (text "z"))
          (contribute! (name 'alpha) (position 30) (text "a"))
          (equal? (names) '(environment alpha principles zeta task))))

(expect "the assembled prompt carries the sections in that order"
        (lambda ()
          (let* ((prompt (assemble))
                 (i (string-contains prompt "the environment"))
                 (j (string-contains prompt "the principles"))
                 (k (string-contains prompt "the task")))
            (and i j k (< i j) (< j k)))))

;;; --- a restatement is a non-event -----------------------------------------
;;; A model that restates its scopes must not grow the prompt or move the prefix, or every
;;; declaration costs a cache miss.
(expect "contributing again under the same name replaces, and does not append"
        (lambda ()
          (let ((before (length (sections))))
            (contribute! (name 'principles) (position 30) (text "the principles"))
            (and (= (length (sections)) before)
                 (equal? (text-of 'principles) "the principles")))))

(expect "assembling twice yields the same string"
        (lambda () (string=? (assemble) (assemble))))

(format #t "~a checks, ~a failure(s)~%" (+ passed failed) failed)
(exit (if (zero? failed) 0 1))
