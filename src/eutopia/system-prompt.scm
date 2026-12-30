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
  ;; The component contract. The operations are reached through the key, not by import:
  ;; sections belong to a load, and a module-level list would make two loads one prompt.
  #:export (component-provides component-version component-config
            system-prompt-effect-body system-prompt-service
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

;; One load's sections. A module-level list would be shared by every load: a second
;; deployment contributing a section would contribute it to the first's prompt.
(define current-load-param (make-parameter #f))
(define default-load (vector '()))

(define (this-load) (or (current-load-param) default-load))
(define (sections-of l) (vector-ref l 0))
(define (set-sections! l v) (vector-set! l 0 v))

(define (system-prompt-section . fields)
  "Add a section. A section has a NAME, a POSITION and its TEXT; position orders the prompt."
  (let ((n (field fields 'name))
        (pos (field fields 'position))
        (t (field fields 'text)))
    (when (not n) (error "system-prompt: a section has a name"))
    (let ((s (list 'section (list 'name n) (list 'position (or pos 0)) (list 'text t))))
      (let ((l (this-load)))
        (set-sections! l (cons s (remove
                                  (lambda (x)
                                    (equal? (cadr (assq 'name (cdr x))) n))
                                  (sections-of l)))))
      s)))

(define (section-name s) (cadr (assq 'name (cdr s))))
(define (section-position s) (cadr (assq 'position (cdr s))))
(define (section-text s) (cadr (assq 'text (cdr s))))

(define (system-prompt-sections)
  "Sections in the order they would appear: by position, ties broken by name so the same set
   assembles the same way twice."
  (sort (reverse (sections-of (this-load)))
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

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-system-prompt))
(define (component-version) "0.1.1")

(define (component-config)
  "What this component's configuration fields are (configuration.md §What a field accepts).

   `personaPrefix` is the text this component places before the deployment's own `persona`
   (instance.md §name, role and persona): a deployment whose identity is stated in the
   document writes `persona`, and one that wants a fixed preamble beside it writes this."
  '((personaPrefix ((type text)))))

(define (system-prompt-service load)
  "What a consumer of this component may call. The load holds the sections, so a consumer
   holding one service cannot read another load's prompt.

   The load is bound around each call, not around the building of the service: a
   parameterisation that ends when this returns leaves every consumer on the default load,
   and two loads become one prompt."
  (define (in-load thunk)
    (parameterize ((current-load-param load)) (thunk)))
  (list 'service
        (cons 'section
              (lambda fields
                (in-load (lambda () (apply system-prompt-section fields)))))
        (cons 'sections (lambda () (in-load system-prompt-sections)))
        (cons 'assemble
              (lambda fields
                (in-load (lambda () (apply system-prompt-assemble fields)))))))

(define (config-field config key)
  (let ((p (and (list? config) (assq key config))))
    (and p (cadr p))))

(define (system-prompt-effect-body ctx config)
  "The component's effect body. Sections are created here, so two loads are two prompts.

   `personaPrefix` is read here and added as the leading section: the field is declared by
   `component-config` and this is its only consumer (configuration.md §What a field accepts)."
  (let ((load (vector '())))
    (let ((prefix (config-field config 'personaPrefix)))
      (when (and prefix (string? prefix) (not (string-null? prefix)))
        (parameterize ((current-load-param load))
          (system-prompt-section (list 'name 'personaPrefix) (list 'position 5)
                                 (list 'text prefix)))))
    (ctx-provide ctx 'eutopia-system-prompt (system-prompt-service load))))
