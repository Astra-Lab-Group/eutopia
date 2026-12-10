;;; eutopia-system-prompt — ordered sections, assembled per call.
;;;
;;; Written from docs/reference/agent.md §The prompt assembler.
;;;
;;; `system-prompt-assemble` is the only operation that builds a prompt. The text contributors
;;; add to the context; this reads from it.

(define-module (eutopia system-prompt)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:export (
            component-provides component-version
            system-prompt-effect-body system-prompt-service service-ref
            system-prompt-section system-prompt-assemble system-prompt-sections
            ;; keyword forms
            name position text agent task))

(define-syntax name
  (syntax-rules () ((_ value) (list 'name value))))
(define-syntax position
  (syntax-rules () ((_ value) (list 'position value))))
(define-syntax text
  (syntax-rules () ((_ value) (list 'text value))))
(define-syntax agent
  (syntax-rules () ((_ value) (list 'agent value))))
(define-syntax task
  (syntax-rules () ((_ value) (list 'task value))))

(define (field fields key)
  (let ((p (assq key fields)))
    (and p (cadr p))))

(define *sections* '())

(define (system-prompt-section . fields)
  "Add a section. A section has a NAME, a POSITION and its TEXT; position orders the prompt."
  (let ((n (field fields 'name))
        (pos (field fields 'position))
        (t (field fields 'text)))
    (when (not n) (error "system-prompt: a section has a name"))
    (let ((s (list 'section (list 'name n) (list 'position (or pos 0)) (list 'text t))))
      (set! *sections* (cons s (remove
                                (lambda (x)
                                  (equal? (cadr (assq 'name (cdr x))) n))
                                *sections*)))
      s)))

(define (section-name s) (cadr (assq 'name (cdr s))))
(define (section-position s) (cadr (assq 'position (cdr s))))
(define (section-text s) (cadr (assq 'text (cdr s))))

(define (system-prompt-sections)
  "Sections in the order they would appear: by position, ties broken by name so the same set
   assembles the same way twice."
  (sort (reverse *sections*)
        (lambda (a b)
          (let ((pa (section-position a)) (pb (section-position b)))
            (if (= pa pb)
                (string<? (symbol->string (section-name a))
                          (symbol->string (section-name b)))
                (< pa pb))))))

(define (system-prompt-assemble . fields)
  "Build the prompt. Pure with respect to the sections: assembling twice on the same sections
   yields the same string."
  (string-concatenate
   (map (lambda (s) (string-append (or (section-text s) "") "\n\n"))
        (system-prompt-sections))))
