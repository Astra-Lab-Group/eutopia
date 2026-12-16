;;; eutopia-hmr — watching and reloading.
;;;
;;; Written from docs/reference/assembly.md §Hot reload.
;;;
;;; HMR watches, and reloads; it does not decide what the new entries are. Two changes in quick
;;; succession are serialised, not interleaved: a reload in progress means the next waits.

(define-module (eutopia hmr)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:export (component-provides component-version
            hmr-effect-body hmr-service
            hmr-watch hmr-unwatch hmr-detect hmr-reload hmr-serialise
            ;; keyword forms
            paths on-change changed))

(define-syntax paths
  (syntax-rules () ((_ value) (list 'paths value))))
(define-syntax on-change
  (syntax-rules () ((_ value) (list 'on-change value))))
(define-syntax changed
  (syntax-rules () ((_ value) (list 'changed value))))

(define (field fields k)
  (let ((p (assq k fields)))
    (and p (cadr p))))

(define *watches* '())    ; list of (paths . on-change)
(define *busy?* #f)       ; a reload in progress
(define *queued* '())     ; changes that arrived during a reload

;; ---------------------------------------------------------------------------
;; Watching
;; ---------------------------------------------------------------------------

(define (hmr-watch . fields)
  "Watch PATHS and call ON-CHANGE when one of them changes. Watching is not reloading: what the
   new entries should be is the loader's answer, not this component's."
  (let ((ps (field fields 'paths))
        (cb (field fields 'on-change)))
    (when (not ps) (error "hmr: a watch needs paths"))
    (set! *watches* (cons (cons ps cb) *watches*))
    (length *watches*)))

(define (hmr-unwatch)
  (set! *watches* '())
    #t)

;; ---------------------------------------------------------------------------
;; Detecting and reloading
;; ---------------------------------------------------------------------------

(define (hmr-detect . fields)
  "Report the changes among the watched paths. The answer is a list of paths, not a decision:
   a configuration change is re-read by the loader, a source change is reloaded and the
   entries that use it are replaced."
  (let ((changed-paths (field fields 'changed)))
    (filter (lambda (p)
              (any (lambda (w) (any (lambda (root)
                                      (string-prefix? root p))
                                    (car w)))
                   *watches*))
            (or changed-paths '()))))

(define (hmr-serialise thunk)
  "Run THUNK, or queue it if a reload is already in progress. Two changes in quick succession
   are serialised, not interleaved."
  (if *busy?*
      (begin
        (set! *queued* (append *queued* (list thunk)))
        'queued)
      (begin
        (set! *busy?* #t)
        (let ((result (catch #t thunk (lambda (k . a) (list 'failed k)))))
          (set! *busy?* #f)
          ;; Drain what arrived while this ran, one at a time.
          (let drain ((q *queued*))
            (when (pair? q)
              (set! *busy?* #t)
              (catch #t (car q) (lambda (k . a) #f))
              (set! *busy?* #f)
              (drain (cdr q))))
          (set! *queued* '())
          result))))

(define (hmr-reload . fields)
  "Reload. The THUNK does the work; this component decides only that reloads do not overlap."
  (let ((thunk (field fields 'on-change)))
    (if thunk
        (hmr-serialise thunk)
        (error "hmr: a reload needs something to do"))))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-hmr))
(define (component-version) "0.1.0")

(define (hmr-service)
  "What a consumer of this component may call."
  (list 'service
        (cons 'watch hmr-watch)
        (cons 'unwatch hmr-unwatch)
        (cons 'detect hmr-detect)
        (cons 'reload hmr-reload)))

(define (hmr-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (ctx-provide ctx 'eutopia-hmr (hmr-service)))
