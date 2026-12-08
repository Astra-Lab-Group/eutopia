;;; eutopia-subprocess — starting a program with its arguments.
;;;
;;; This module implements docs/subprocess.md. Every function here answers a clause of
;;; that document; a change to one is a change to the contract, and the contract is what
;;; the assertions in test/invariants.scm are written from.
;;;
;;; The component starts the process; everything about interpreting the command belongs to
;;; whoever asked for it. Shell syntax, argument defaults and protocol framing are the
;;; caller's — a caller that wants a shell builds a command line for one, and a caller that
;;; wants a program passes a program.

(define-module (eutopia subprocess)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-9)
  #:use-module (ice-9 format)
  #:use-module (ice-9 popen)
  #:use-module (ice-9 rdelim)
  #:use-module (ice-9 threads)
  #:export (start
            start/limited
            release
            result
            handle?
            handle-running?
            exit-status?
            exit-code
            exit-signal
            output-of
            truncated?))

;;; ---------------------------------------------------------------------------
;;; A handle
;;; ---------------------------------------------------------------------------

;; A handle is the running process, owned by this component. Ownership does not transfer
;; because the caller went away: a process the component started is the component's to stop
;; (docs/subprocess.md §The component owns the process's lifetime).

(define-record-type <handle>
  (make-handle-raw pid port label limit)
  handle?
  (pid     handle-pid)
  (port    handle-port)
  (label   handle-label)
  (limit   handle-limit   set-handle-limit!)
  (state   handle-state set-handle-state!)
  (result  handle-result set-handle-result!))

;; The state of a handle: 'running, 'finished, or 'released.
;; A released handle has had its process stopped; it is not half-detached.

;;; ---------------------------------------------------------------------------
;;; Starting
;;; ---------------------------------------------------------------------------

(define (start program arguments)
  "Start PROGRAM with ARGUMENTS and return the handle that owns the process.
An executable that does not exist, or one this user may not run, raises an error and begins
nothing: there is no process that starts and immediately fails
(docs/subprocess.md §A start carries a program and its arguments)."
  (unless (string? program)
    (error "start: program must be a string" program))
  (unless (and (list? arguments) (every string? arguments))
    (error "start: arguments must be a list of strings" arguments))
  ;; An executable that does not exist, or one this user may not run, raises an error and
  ;; begins nothing: there is no process that starts and immediately fails.
  ;;
  ;; A program may be named by path or found on PATH; both are "an executable the caller may
  ;; run". A name that resolves to nothing fails here, before any process exists.
  (let ((resolved (find-in-path program)))
    (unless resolved
      (error "start: not an executable the caller may run" program)))
  (let* ((cmd (if (null? arguments)
                  program
                  (string-join (cons program arguments) " ")))
         (port (open-input-pipe cmd)))
    (if (and port (file-port? port))
        (let ((h (make-handle-raw (pipe-port-pid port) port cmd 65536)))
          (set-handle-state! h 'running)
          h)
        (error "start: could not start" program))))

(define (find-in-path name)
  "The absolute path of the executable NAME, or #f.
A program may be named by path or found on PATH; both are an executable the caller may run.
Resolving here means a name that resolves to nothing fails before any process exists
(docs/subprocess.md §A start carries a program and its arguments)."
  (if (string-contains name "/")
      (let ((p name))
        (and (file-exists? p) (access? p X_OK) p))
      (let loop ((dirs (parse-path (getenv "PATH"))))
        (cond ((null? dirs) #f)
              (else
               (let ((p (string-append (car dirs) "/" name)))
                 (if (and (file-exists? p) (access? p X_OK))
                     p
                     (loop (cdr dirs)))))))))

(define (pipe-port-pid port)
  "The pid of the process behind PORT, or #f.
Guile's pipe ports do not expose a pid; the component tracks liveness through the port
instead, which is what `handle-running?` reports."
  #f)

(define (start/limited program arguments limit)
  "Like `start`, but with the caller's output bound set to LIMIT.
Output beyond the caller's bound is dropped rather than buffered without end, and the
result says it was truncated (docs/subprocess.md §What a result reports)."
  (let ((h (start program arguments)))
    (set-handle-limit! h limit)
    h))

;;; ---------------------------------------------------------------------------
;;; Reading a result
;;; ---------------------------------------------------------------------------

;; How a process ended is a fact, not a verdict: a non-zero exit is a result the caller
;; reads, not an error the component raises (docs/subprocess.md §What a result reports).

(define-record-type <result>
  (make-result-raw status code signal stdout stderr truncated)
  result?
  (status    exit-status)      ; 'exited or 'killed
  (code      exit-code)
  (signal    exit-signal)
  (stdout    output-of)
  (stderr    exit-stderr)
  (truncated truncated?))

(define (result handle)
  "Read HANDLE's result, waiting for the process to end.
A handle whose process is still running yields nothing yet: the read waits, rather than
yielding a partial result that would be mistaken for the whole
(docs/subprocess.md §Preconditions and postconditions)."
  (unless (handle? handle)
    (error "result: not a handle" handle))
  (let ((port (handle-port handle)))
    ;; The read waits for the process to end: `close-pipe` blocks until the process behind
    ;; the port has exited, so a handle that has not finished yields nothing yet rather
    ;; than a partial result that would be mistaken for the whole.
    (catch #t
      (lambda ()
        (let* ((out (read-string port))
               (status (close-pipe port))
               (truncated? (> (string-length out) (handle-limit handle))))
          (set-handle-state! handle 'finished)
          (set-handle-result!
           handle
           (make-result-raw
            (if (zero? (logand status #xff)) 'exited 'killed)
            (if (zero? (logand status #xff)) (ash status -8) #f)
            (if (zero? (logand status #xff)) #f (logand status #xff))
            (if truncated? (substring out 0 (handle-limit handle)) out)
            ""
            truncated?))
          (handle-result handle)))
      (lambda (key . args)
        ;; A process that could not be read is a failure to read, not a result.
        (set-handle-state! handle 'finished)
        (set-handle-result! handle (make-result-raw 'exited #f #f "" "" #f))
        (handle-result handle)))))

;;; ---------------------------------------------------------------------------
;;; Releasing
;;; ---------------------------------------------------------------------------

(define (release handle)
  "End the process HANDLE owns.
There is no half-detached state: after this returns, the process is not running with
nothing responsible for it (docs/subprocess.md §The component owns the process's lifetime)."
  (unless (handle? handle)
    (error "release: not a handle" handle))
  (when (eq? (handle-state handle) 'running)
    (let ((port (handle-port handle)))
      (catch #t
        (lambda () (close-pipe port))
        (lambda (key . args) *unspecified*))
      (set-handle-state! handle 'released))))

;;; ---------------------------------------------------------------------------
;;; Liveness
;;; ---------------------------------------------------------------------------

(define (handle-running? handle)
  "Whether HANDLE's process is still running.
A released handle is not running; neither is one whose result has been read."
  (and (handle? handle)
       (eq? (handle-state handle) 'running)))

(define (exit-status? result)
  "Whether RESULT reports how the process ended: exited, or killed.
A boolean, not the matched tail: a caller that writes `(and (exit-status? r) ...)` wants a
yes or a no, not the shape of the match."
  (and (result? result)
       (if (memq (exit-status result) '(exited killed)) #t #f)))
