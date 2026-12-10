;;; eutopia-assembly — a document path becomes a running instance, through the kernel.
;;;
;;; Written from docs/reference/assembly.md §The interface and §The split. Assembly is the
;;; first stage that causes anything: it resolves no names.
;;;
;;; Two entry points, and the difference between them is where the document comes from.
;;; `assembly-start` takes rows and never reads a document, so what it runs is what
;;; composition produced — a change between composing and starting is not silently picked
;;; up. `assembly-load` reads the document once, composes it and starts it, so a caller
;;; that has only a path reaches a running instance in one call.
;;;
;;; The kernel is `eutopia-cordis`. Assembly calls it; a component that could activate
;;; without the kernel would be a second lifecycle authority.

(define-module (eutopia assembly)
  #:use-module (eutopia service)
  #:use-module (eutopia loader)
  #:use-module (eutopia composition)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-9)
  #:use-module (ice-9 format)
  #:use-module (eutopia cordis)
  #:export (component-provides component-version
            assembly-effect-body assembly-service
            assembly-load assembly-start assembly-stop assembly-instance?
            assembly-instance-root assembly-instance-components))

;; ---------------------------------------------------------------------------
;; Finding a row's component definition
;; ---------------------------------------------------------------------------

;; A row names a module, and that module exports the effect body assembly runs. Reading the
;; definition is the only thing assembly does with a row's name; it never resolves one.
(define (row-field row key)
  (let ((p (assq key (cdr row))))
    (and p (cadr p))))

(define (dependency-keys rows row)
  "The keys ROW's injected ids resolve to.

   `inject` names ids, because an instance is keyed by id; the kernel waits on keys, because a
   service is reached by the name its provider publishes. The mapping is the providing row's
   `name`, and an id with no row is a construction failure rather than a component that waits
   forever."
  (map (lambda (id)
         (let ((provider (find (lambda (r) (eq? (row-field r 'id) id)) rows)))
           (unless provider
             (throw 'assembly-no-provider
                    (format #f "~a injects ~a, and no row carries that id"
                            (row-field row 'id) id)))
           (row-field provider 'name)))
       (composition-inject-of row)))

(define (definition-for rows row)
  "The component definition ROW names: its name, its dependencies, its effect body."
  (let* ((module-name (row-field row 'module))
         (iface (catch #t
                  (lambda () (resolve-interface module-name))
                  (lambda (key . args)
                    (throw 'assembly-no-module
                           (format #f "no module at ~a" module-name)))))
         (body-name (component-body-name row))
         (v (module-variable iface body-name)))
    (unless v
      (throw 'assembly-no-body
             (format #f "~a exports no ~a" module-name body-name)))
    ;; The body's arity is the kernel's contract: it is called as (body ctx config).
    (component (row-field row 'name)
               (dependency-keys rows row)
               (variable-ref v))))

(define (component-body-name row)
  "The effect body's export name: the component name without its repository prefix, plus
   `-effect-body`."
  (let* ((s (symbol->string (row-field row 'name)))
         (parts (string-split s #\-))
         (local (if (and (pair? parts) (string=? (car parts) "eutopia"))
                    (cdr parts)
                    parts)))
    (string->symbol
     (string-append (string-join local "-") "-effect-body"))))

;; ---------------------------------------------------------------------------
;; An instance
;; ---------------------------------------------------------------------------

(define-record-type <running>
  (make-running root unloads)
  running?
  (root    running-root)
  (unloads running-unloads))

(define (assembly-instance? x) (running? x))
(define (assembly-instance-root x) (running-root x))
(define (assembly-instance-components x)
  "The component ids this instance activated, in the order it activated them."
  (map car (running-unloads x)))

(define (topological-order rows)
  "ROWS ordered so a provider precedes every row that injects it. A cycle is a construction
   failure: the graph would never resolve."
  (let loop ((remaining rows) (done '()) (order '()))
    (cond
     ((null? remaining) (reverse order))
     (else
      (let* ((ready (filter (lambda (r)
                              (every (lambda (d) (memq d done))
                                     (composition-inject-of r)))
                            remaining)))
        (when (null? ready)
          (throw 'assembly-cycle
                 (format #f "the rows form a cycle; stuck at ~a"
                         (map composition-id-of remaining))))
        (loop (remove (lambda (r) (memq r ready)) remaining)
              (append (map composition-id-of ready) done)
              (append (reverse ready) order)))))))

(define (composition-id-of row) (row-field row 'id))
(define (composition-inject-of row)
  (let ((p (assq 'inject (cdr row))))
    (if p (cdr p) '())))

(define (row-config row)
  (let ((p (assq 'config (cdr row))))
    (if p (cadr p) '())))

;; ---------------------------------------------------------------------------
;; Start and stop
;; ---------------------------------------------------------------------------

(define (assembly-load . fields)
  "A document path becomes a running instance: read, compose, start.

   The document is read once, here, and what starts is what that read produced — the three
   stages are not re-run against a later version of the file. FIELDS is what `loader-read`
   takes, so a caller passes `(path \"...\")` and nothing else."
  (let* ((doc (apply loader-read fields))
         (rows (composition-compose doc)))
    (assembly-start rows)))

(define (assembly-start rows)
  "ROWS become a running instance. Each row's effect body runs through the kernel, in
   dependency order; the returned handle unloads every component when it is stopped."
  (let* ((ordered (topological-order rows))
         (root (root-context))
         (unloads
          (fold (lambda (row acc)
                  (let* ((def (definition-for rows row))
                         (unload (ctx-use root def (row-config row))))
                    (append acc (list (cons (composition-id-of row) unload)))))
                '()
                ordered)))
    (make-running root unloads)))

(define (assembly-stop instance)
  "Unloads every component the instance activated, in reverse activation order."
  (unless (running? instance)
    (error "assembly: stop needs an instance" instance))
  (for-each (lambda (pair) ((cdr pair)))
            (reverse (running-unloads instance)))
  'stopped)

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-assembly))
(define (component-version) "0.1.0")

(define (assembly-service)
  "What a consumer of this component may call."
  (list 'service
        (cons 'start assembly-start)
        (cons 'stop assembly-stop)))

(define (assembly-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (ctx-provide ctx 'eutopia-assembly (assembly-service)))
