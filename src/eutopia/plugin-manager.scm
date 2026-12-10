;;; eutopia-plugin-manager — changing the set while the instance runs.
;;;
;;; Written from docs/reference/assembly.md §Changing the set.
;;;
;;; The manager changes entries, not processes. Removing an entry causes the kernel to unload
;;; the component; that is an effect of the change, not an action this component performs. It
;;; classifies a change into one of three levels so the caller knows how much to rebuild.

(define-module (eutopia plugin-manager)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:export (
            component-provides component-version
            plugin-manager-effect-body plugin-manager-service service-ref
            change-classify
            plugin-manager-add plugin-manager-remove plugin-manager-replace
            plugin-manager-entries
            ;; keyword forms
            field volatile? id config))

(define-syntax field
  (syntax-rules () ((_ value) (list 'field value))))
(define-syntax volatile?
  (syntax-rules () ((_ value) (list 'volatile? value))))
(define-syntax id
  (syntax-rules () ((_ value) (list 'id value))))
(define-syntax config
  (syntax-rules () ((_ value) (list 'config value))))

(define (field-of fields key)
  (let ((p (assq key fields)))
    (and p (cadr p))))

;; ---------------------------------------------------------------------------
;; Three levels, not two
;; ---------------------------------------------------------------------------

;; assembly.md: "A configuration field that the component declares as `volatile` is written
;; back without a restart; any other configuration field restarts the component's fiber; a
;; structural change rebuilds the entry. The middle level exists because restarting a fiber is
;; cheap and reloading a module is not."
(define *structural-fields* '(name inject isolate group))

(define (change-classify . fields)
  "Classify a change. The FIELD names what changed; VOLATILE? says whether the component
   declared that configuration field volatile."
  (let ((f (field-of fields 'field))
        (volatile (field-of fields 'volatile?)))
    (cond
     ((memq f *structural-fields*) 'rebuild)
     ((and (eq? f 'config) volatile) 'write-back)
     (else 'restart))))

;; ---------------------------------------------------------------------------
;; The set of entries
;; ---------------------------------------------------------------------------

;; The entry set belongs to a load of this component. A module-level list would make two
;; loads one set: a change to one deployment's entries would be a change to another's.
(define current-load-param (make-parameter #f))
(define default-load (vector '()))

(define (this-load) (or (current-load-param) default-load))
(define (plugin-entries) (vector-ref (this-load) 0))
(define (set-plugin-entries! v) (vector-set! (this-load) 0 v))

(define (plugin-manager-entries)
  (reverse (plugin-entries)))

(define (plugin-manager-add entry)
  "Add a new entry. A new `id` activates a component and changes nothing else."
  (when (not (pair? entry))
    (error "plugin-manager: an entry is a pair"))
  (set-plugin-entries! (cons entry (plugin-entries)))
  (length (plugin-entries)))

(define (plugin-manager-remove . fields)
  "Remove the entry with the given ID. The kernel unloads what that entry activated."
  (let ((target (field-of fields 'id)))
    (let ((before (length (plugin-entries))))
      (set-plugin-entries! (remove (lambda (e) (equal? (entry-id e) target)) (plugin-entries)))
      (if (= before (length (plugin-entries)))
          (error "plugin-manager: no entry with id " target)
          (length (plugin-entries))))))

(define (plugin-manager-replace . fields)
  "Replace the entry with the given ID. Replacing means writing an entry with the same id."
  (let ((target (field-of fields 'id))
        (new-config (field-of fields 'config)))
    (let loop ((acc '()) (rest (plugin-entries)) (found #f))
      (cond
       ((null? rest)
        (if found
            (begin (set-plugin-entries! (reverse acc)) #t)
            (error "plugin-manager: no entry with id " target)))
       (else
        (let ((e (car rest)))
          (if (equal? (entry-id e) target)
              (loop (cons (with-config e new-config) acc) (cdr rest) #t)
              (loop (cons e acc) (cdr rest) found))))))))

(define (entry-id entry)
  (let ((p (assq 'id (cdr entry))))
    (and p (cadr p))))

(define (with-config entry new-config)
  "An entry's config field, replaced. The shape of the value belongs to the component."
  (define (walk items)
    (cond
     ((null? items) (list (list 'config new-config)))
     ((and (pair? (car items)) (eq? (caar items) 'config))
      (cons (list 'config new-config) (cdr items)))
     (else (cons (car items) (walk (cdr items))))))
  (cons (car entry) (walk (cdr entry))))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-plugin-manager))
(define (component-version) "0.1.0")

(define (service-ref service key)
  "The operation KEY of SERVICE; one it does not carry is an error at the call site."
  (let ((p (assq key (cdr service))))
    (if p (cdr p) (error "eutopia-plugin-manager: the service has no" key))))

(define (plugin-manager-service)
  "What a consumer of this component may call."
  (list 'service
        (cons 'classify change-classify)
        (cons 'add plugin-manager-add)
        (cons 'remove plugin-manager-remove)
        (cons 'replace plugin-manager-replace)
        (cons 'entries plugin-manager-entries)))

(define (plugin-manager-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (ctx-provide ctx 'eutopia-plugin-manager (plugin-manager-service)))

