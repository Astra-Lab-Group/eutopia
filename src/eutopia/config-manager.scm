;;; eutopia-config-manager — the document as data.
;;;
;;; Written from docs/reference/assembly.md §Editing a document.
;;;
;;; Reads and writes an instance document; applies nothing. Writing produces a new document,
;;; and the loader and the kernel decide what that means.

(define-module (eutopia config-manager)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:export (component-provides component-version
            config-manager-effect-body config-manager-service
            config-manager-read config-manager-write
            config-manager-get config-manager-set
            ;; keyword forms
            path key value))

(define-syntax path
  (syntax-rules () ((_ value) (list 'path value))))
(define-syntax key
  (syntax-rules () ((_ value) (list 'key value))))
(define-syntax value
  (syntax-rules () ((_ value) (list 'value value))))

(define (field fields k)
  (let ((p (assq k fields)))
    (and p (cadr p))))

(define (config-manager-read . fields)
  "Read the document at PATH as data. The document is a value, not a parsed projection: what
   it means is a question for the loader."
  (let ((p (field fields 'path)))
    (when (not p) (error "config-manager: a read needs a path"))
    (when (not (file-exists? p))
      (error "config-manager: no document at " p))
    (call-with-input-file p
      (lambda (port)
        (let ((doc (catch #t (lambda () (read port))
                           (lambda (k . a) 'unreadable))))
          (if (eq? doc 'unreadable)
              (error "config-manager: the document at " p " is not readable")
              doc))))))

(define (config-manager-write doc . fields)
  "Write DOC as the whole document at PATH. A write is atomic and whole: the document is a
   single value, and a partially written one is not a document."
  (let ((p (field fields 'path)))
    (when (not p) (error "config-manager: a write needs a path"))
    (when (not (pair? doc)) (error "config-manager: not a document"))
    (let ((tmp (string-append p ".tmp")))
      (call-with-output-file tmp
        (lambda (port)
          (write doc port)
          (newline port)
          (force-output port)))
      (rename-file tmp p))
    p))

;; ---------------------------------------------------------------------------
;; Reading and writing one field
;; ---------------------------------------------------------------------------

(define (config-manager-get doc . fields)
  "Read one field out of the document. Absence is #f, not an error: a document may not carry
   the field, and a caller deciding a default is a caller's business."
  (let ((k (field fields 'key)))
    (let ((p (assq k (if (and (pair? doc) (eq? (car doc) 'eutopia)) (cdr doc) doc))))
      (and p (cdr p)))))

(define (config-manager-set doc . fields)
  "Return a new document with one field set. The value is the caller's; this component does
   not know the shape of any component's config."
  (let ((k (field fields 'key)) (v (field fields 'value)))
    (if (and (pair? doc) (eq? (car doc) 'eutopia))
        (cons 'eutopia (set-field (cdr doc) k v))
        (set-field doc k v))))

(define (set-field items k v)
  (cond
   ((null? items) (list (cons k v)))
   ((and (pair? (car items)) (eq? (caar items) k))
    (cons (cons k v) (cdr items)))
   (else (cons (car items) (set-field (cdr items) k v)))))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-config-manager))
(define (component-version) "0.1.0")

(define (config-manager-service . rest)
  "What a consumer of this component may call.

   With a CTX the service answers the document the deployment runs with: a read or write
   naming no path uses the `eutopia-document-path` the program put on the context, so a
   caller asks the manager instead of opening the document itself."
  (let* ((ctx (and (pair? rest) (car rest)))
         (doc-path (lambda (fields)
                     (or (field fields 'path)
                         (and ctx (ctx-ref/unchecked ctx 'eutopia-document-path #f))))))
    (list 'service
          (cons 'read (lambda fields
                        (apply config-manager-read
                               (list (list 'path (doc-path fields))))))
          (cons 'write (lambda (doc . fields)
                         (apply config-manager-write doc
                                (list (list 'path (doc-path fields))))))
          (cons 'get config-manager-get)
          (cons 'set config-manager-set))))

(define (config-manager-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (ctx-provide ctx 'eutopia-config-manager (config-manager-service ctx)))
