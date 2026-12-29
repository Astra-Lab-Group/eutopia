;;; The 0.1.0 acceptance condition this suite exists for: an instance document alone
;;; produces a running harness.
;;;
;;; assembly.md §Composition: profile expansion, patch application and resolution produce
;;; rows with no module opened. §The interface: assembly turns rows into a running instance
;;; through the kernel.
;;;
;;; The document here is written as data, the way `loader-read` would produce it.

(use-modules (srfi srfi-1)
             (ice-9 format)
             (eutopia service)
             (eutopia session)
             (eutopia cordis)
             (eutopia composition)
             (eutopia loader)
             (eutopia llm)
             (eutopia assembly))

(define passed 0)
(define failed 0)

(define-syntax check-that
  (syntax-rules ()
    ((_ description expr)
     (let ((result (catch #t (lambda () expr)
                          (lambda (key . args) (cons 'raised (cons key args))))))
       (if (eq? result #t)
           (begin (format #t "ok   ~a~%" description) (set! passed (+ passed 1)))
           (begin (format #t "FAIL ~a~%     got: ~s~%" description result)
                  (set! failed (+ failed 1))))))))

(define (a-row id name . rest)
  (append (list 'component (list 'id id) (list 'name name))
          rest))

;;; instance.md: a missing `instance` is a construction error. Every document here names the
;;; deployment it describes, so the fixtures do too.
(define (a-document . forms)
  (cons (list 'instance (list 'name "probe") (list 'role 'executor)) forms))

;;; ---------------------------------------------------------------------------
;;; A document names a profile, and the profile names bundles.
;;; ---------------------------------------------------------------------------

(check-that "a document naming only a profile composes to the profile's rows"
  (let ((rows (composition-compose (a-document (list 'profile 'base)))))
    (and (pair? rows)
         (if (every (lambda (r) (assq 'module (cdr r))) rows) #t #f))))

(check-that "the rows the base profile produces name modules, not paths"
  (let ((rows (composition-compose (a-document (list 'profile 'base)))))
    (if (every (lambda (r) (list? (cdr (assq 'module (cdr r))))) rows) #t #f)))

(check-that "a document naming a component no module provides fails before anything starts"
  (eq? 'composition-missing
       (catch #t
         (lambda ()
           (composition-compose
            (a-document (cons 'components (list (a-row 'x 'eutopia-nothing
                                                        (list 'version "0.1.0"))))))
           #f)
         (lambda (key . args) key))))

(check-that "a document writing both a profile and components is a construction error"
  (eq? 'composition-alternatives
       (catch #t
         (lambda ()
           (composition-compose
            (a-document (list 'profile 'base)
                        (cons 'components (list (a-row 's 'eutopia-session
                                                       (list 'version "0.1.0"))))))
           #f)
         (lambda (key . args) key))))

;;; ---------------------------------------------------------------------------
;;; Rows become a running instance.
;;; ---------------------------------------------------------------------------

(check-that "assembly starts the composed rows, and stops them again"
  (let* ((rows (composition-compose (a-document (list 'profile 'base))))
         (instance (assembly-start rows)))
    (and (assembly-instance? instance)
         (pair? (assembly-instance-components instance))
         (eq? (assembly-stop instance) 'stopped))))

(check-that "the components an instance activated are the rows it was given"
  (let* ((rows (composition-compose (a-document (list 'profile 'base))))
         (instance (assembly-start rows))
         (activated (assembly-instance-components instance)))
    (let ((same (every (lambda (id)
                         (any (lambda (r) (eq? (cadr (assq 'id (cdr r))) id)) rows))
                       activated)))
      (assembly-stop instance)
      same)))

;;; ---------------------------------------------------------------------------
;;; The whole path: a document reaches a component through the context.
;;; ---------------------------------------------------------------------------

(check-that "a composed row's effect body runs, and what it provides is reachable"
  (let* ((rows (composition-compose
                (a-document (cons 'components
                                  (list (a-row 'llm 'eutopia-llm (list 'version "0.3.0")))))))
         (instance (assembly-start rows))
         (root (assembly-instance-root instance)))
    (let ((service (ctx-ref root 'eutopia-llm)))
      (assembly-stop instance)
      (and service (procedure? (service-ref service 'call))))))


;;; ---------------------------------------------------------------------------
;;; One call takes a document path to a running instance.
;;;
;;; assembly.md §The interface: the three stages are documented separately, and a caller
;;; that needs a running instance needs all three. Combining them is what makes "an instance
;;; document alone produces a running harness" one action rather than three.
;;; ---------------------------------------------------------------------------

;; This suite owns its instance document, including the `scripted` provider.
;; Reading it without the format registered fails at the model layer, before assembly is
;; asked anything — a failure aimed at nothing.
(define (scripted-format request)
  (llm-message (list 'role 'assistant)
               (list 'content
                     (list (text-block (string-append "answered by "
                                                      (or (assq-ref request 'model) "?")))))))

(llm-register-format! 'scripted scripted-format)

(check-that "a document path alone produces a running instance"
  (let ((file (string-append (or (getenv "TMPDIR") "/tmp")
                             "/eutopia-assembly-" (number->string (getpid)) ".scm")))
    (call-with-output-file file
      (lambda (port)
        (write '(eutopia
                 (instance (name "assembly") (role executor))
                 (components
                  (component (id session) (name eutopia-session) (version "0.2.0"))
                  (component (id agent) (name eutopia-agent) (version "0.1.0"))
                  (component (id loop) (name eutopia-agent-loop) (version "0.2.0"))
                  (component (id llm) (name eutopia-llm) (version "0.3.0")
                             (config ((format scripted) (model "scripted-model")
                                      (endpoint "memory://") (window 200000)))))) port)))
    (dynamic-wind
      (lambda () #t)
      (lambda ()
        (let ((instance (assembly-load (path file))))
          (and (assembly-instance? instance)
               (pair? (assembly-instance-components instance))
               (begin (assembly-stop instance) #t))))
      (lambda () (delete-file file)))))

(check-that "a path with no document fails, and nothing starts"
  (eq? #t (catch #t
            (lambda ()
              (assembly-load (path "/tmp/eutopia-no-such-document.scm"))
              #f)
            (lambda (key . args) #t))))


;;; ---------------------------------------------------------------------------
;;; A row that injects is a row that reads.
;;;
;;; assembly.md §Configuration reaches the component: a component that declares `inject`
;;; reads those services from the context. The kernel waits on keys, and `inject` names ids,
;;; so a row whose ids are passed through unresolved waits forever and its effect body never
;;; runs — the component is loaded and provides nothing.
;;; ---------------------------------------------------------------------------

(check-that "a row that injects another activates, and both services are reachable"
  (let* ((rows (composition-compose (a-document (list 'profile 'base))))
         (instance (assembly-start rows))
         (root (assembly-instance-root instance)))
    ;; `session-projection` injects `session` in the base bundle: if the injected id reached
    ;; the kernel instead of the provider's key, this row would be waiting and the key would
    ;; read #f.
    (let ((session (ctx-ref root 'eutopia-session))
          (projection (ctx-ref root 'eutopia-session-projection)))
      (assembly-stop instance)
      (if (and session projection) #t #f))))

;;; ---------------------------------------------------------------------------
;;; A profile is a form of clauses: bundles, components it adds, servers it starts.
;;; ---------------------------------------------------------------------------

;;; assembly.md (Bundles and profiles are modules): a profile's form is a list of clauses.
;;; The acp profile carries (serve acp), the web profile (serve web); a deployment's own
;;; (serve NAME) adds to or replaces its profile's.
(check-that "a profile's serve clause is the server the document starts"
  (let ((servers (composition-servers-of
                  (a-document (list 'profile 'acp)))))
    (and (memq 'acp servers) #t)))

(check-that "the web profile starts the interface server"
  (let ((servers (composition-servers-of (a-document (list 'profile 'web)))))
    (and (memq 'web servers) #t)))

(check-that "the standard profile starts no server"
  (let ((servers (composition-servers-of (a-document (list 'profile 'standard)))))
    (null? servers)))

(check-that "a deployment's serve clause adds to its profile's"
  (let ((servers (composition-servers-of
                  (a-document (list 'profile 'acp) (list 'serve 'direct)))))
    (and (memq 'acp servers) (memq 'direct servers) #t)))

(check-that "a profile whose form names a component clause carries that row"
  ;; `base` is the four-row minimal form: its rows are the component clauses it writes,
  ;; so the row is present and named the module the clause named.
  (let* ((rows (composition-compose (a-document (list 'profile 'base))))
         (ids (map composition-row-id rows)))
    (and (memq 'session ids) (memq 'llm ids) (memq 'agent ids) #t)))

(format #t "~%~a passed, ~a failed~%" passed failed)
(exit (if (zero? failed) 0 1))
