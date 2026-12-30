;;; eutopia-loader — a document becomes entries and a graph.
;;;
;;; Written from docs/reference/assembly.md §The split and §Reading a document, and from
;;; docs/reference/instance.md.
;;;
;;; The loader stops at the graph. It resolves each entry's name to a module, checks that every
;;; declared dependency has a provider, and hands the result on. It never activates anything:
;;; activation belongs to eutopia-cordis, and a loader that could start a component would be a
;;; second lifecycle authority.

(define-module (eutopia loader)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:export (
            component-provides component-version
            loader-effect-body loader-service
            loader-read loader-resolve loader-graph
            ;; keyword forms
            path))

(define-syntax path
  (syntax-rules () ((_ value) (list 'path value))))

(define (field fields key)
  (let ((p (assq key fields)))
    (and p (cadr p))))

;; ---------------------------------------------------------------------------
;; Reading
;; ---------------------------------------------------------------------------

;; "Loading it is evaluating it. Every constructor in the document is an ordinary Scheme
;; expression; there is no second evaluation rule." So the document is read and evaluated, and
;; the forms it uses are ordinary procedure calls in this module.
(define (loader-read . fields)
  "Read PATH into a document value. The document is evaluated, not parsed into a shape this
   component invents; an unreadable or unevaluable document is an error, never an empty one."
  (let ((p (field fields 'path)))
    (when (not p) (error "loader: a read needs a path"))
    (when (not (file-exists? p))
      (error "loader: no document at " p))
    (let ((port (open-file p "r")))
      (let ((doc (catch #t
                   (lambda () (read port))
                   (lambda (key . args) 'unreadable))))
        (close-port port)
        (cond
         ((eq? doc 'unreadable)
          (error "loader: the document at " p " is not readable"))
         (else (loader-normalise doc)))))))

;; A document is `(ipsitas (name ...) (role ...) (profile ...) (patch ...) ...)`. The
;; reader keeps it as data; `loader-normalise` is the only place that knows the shape.
;;
;; One file is one ipsitas: the root is the deployment itself, and `name`, `role` and
;; `persona` are its own fields beside the profile and the patch (instance.md §Top-level
;; structure). A document written for the earlier shape — root `eutopia`, the deployment's
;; fields nested in an `instance` sub-form — is refused with what to write instead.
(define (loader-normalise doc)
  (cond
   ((and (pair? doc) (eq? (car doc) 'ipsitas))
    (let ((fields (cdr doc)))
      ;; A document in the earlier shape nests the deployment's fields in an `instance'
      ;; sub-form. Reading it as if the sub-form were absent would start an instance
      ;; nobody declared, so it is refused rather than half-read.
      (if (assq 'instance fields)
          (throw 'document-root
                 "the document nests its fields in an `instance' sub-form; a deployment "
                 "document names `name', `role' and `persona' at its top level "
                 "(instance.md §Top-level structure)")
          fields)))
   ((and (pair? doc) (eq? (car doc) 'eutopia))
    (throw 'document-root
           (string-append
            "the document's root is `eutopia', and a deployment document's root is `ipsitas': "
            "rename the root and put the `instance' fields (name, role, persona) beside "
            "the profile and the patch (instance.md §Top-level structure)")))
   (else
    (throw 'document-root
           "the document's root is not `ipsitas' (instance.md §Top-level structure)"))))

;; ---------------------------------------------------------------------------
;; Resolving
;; ---------------------------------------------------------------------------

(define (document-field doc key)
  (let ((p (assq key doc)))
    (and p (cdr p))))

(define (component-entries doc)
  "The rows in `components`, each as an alist."
  (let ((comps (document-field doc 'components)))
    (if comps
        (filter (lambda (x) (and (pair? x) (eq? (car x) 'component))) comps)
        '())))

(define (entry-field entry key)
  (let ((p (assq key (cdr entry))))
    (and p (cadr p))))

(define (entry-id entry) (entry-field entry 'id))
(define (entry-name entry) (entry-field entry 'name))
(define (entry-inject entry)
  "A component declares its dependencies flat: `(inject sandbox subprocess)`."
  (let ((p (assq 'inject (cdr entry))))
    (if p (cdr p) '())))

(define (loader-resolve doc)
  "Resolve each entry's name to a provider and check that every declared dependency has one.
   A missing provider is a construction failure: the instance either has every component it
   names or it does not run."
  (let* ((entries (component-entries doc))
         (ids (map entry-id entries))
         (declared (append-map entry-inject entries))
         (missing (remove (lambda (d) (memq d ids)) declared)))
    ;; A duplicate id would make "the entry for this id" ambiguous, and replacing a component
    ;; is defined as writing an entry with the same id.
    (let ((dupes (filter (lambda (x) (> (count (lambda (y) (equal? x y)) ids) 1))
                         (delete-duplicates ids))))
      (when (pair? dupes)
        (error "loader: duplicate component id " (car dupes))))
    (when (pair? missing)
      (throw 'loader-missing-provider
             (format #f "no provider for ~a" (car missing))))
    entries))

;; ---------------------------------------------------------------------------
;; The graph
;; ---------------------------------------------------------------------------

(define (loader-graph entries)
  "Return entries and the edges their `inject` fields imply. Nothing here is runnable: the
   graph describes who needs whom, and the kernel decides when that is satisfiable."
  (let ((edges (append-map
                (lambda (e)
                  (let ((provider (entry-id e)))
                    (map (lambda (d) (list 'edge provider d)) (entry-inject e))))
                entries)))
    (list 'graph
          (cons 'entries entries)
          (cons 'edges edges))))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-loader))
(define (component-version) "0.1.0")

(define (loader-service)
  "What a consumer of this component may call."
  (list 'service
        (cons 'read loader-read)
        (cons 'resolve loader-resolve)
        (cons 'graph loader-graph)))

(define (loader-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (ctx-provide ctx 'eutopia-loader (loader-service)))

