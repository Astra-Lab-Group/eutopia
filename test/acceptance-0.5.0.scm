;;; 0.5.0 acceptance — the ACP profile as a working surface.
;;;
;;; PLAN.md §0.5.0 states three conditions. They are driven here through the product's own
;;; entry: an instance document that names `(profile acp)`, `boot-sessions` to make the
;;; harness's session source, and the profile's own protocol-acp service to serve one
;;; connection over it. A scripted model keeps the run offline and free.
;;;
;;; Nothing is stubbed and nothing is rebuilt here: the profile's rows assemble the host,
;;; the adapter, the access row and the tool surface, and the connection is the service the
;;; profile provided. Replace the profile with one that lacks those rows and the suite fails.

(use-modules (srfi srfi-1)
             (ice-9 format)
             (ice-9 ports)
             (eutopia service)
             (eutopia cordis)
             (eutopia assembly)
             (eutopia llm)
             (eutopia program)
             (eutopia acp-app)
             (eutopia protocol-acp))

(define passed 0)
(define failed 0)

(define (check name thunk)
  (let ((result (catch #t thunk (lambda (key . args) (cons 'error (cons key args))))))
    (cond ((eq? result #t)
           (set! passed (+ passed 1))
           (format #t "ok   ~a~%" name))
          (else
           (set! failed (+ failed 1))
           (format #t "FAIL ~a~%" name)
           (unless (eq? result #f)
             (format #t "     ~a~%" result))))))

(define-syntax check-that
  (syntax-rules ()
    ((_ name expr) (check name (lambda () expr)))))

;; ---------------------------------------------------------------------------
;; A model that produces text as it arrives: two deltas, then the message the
;; loop concludes with. The deltas are what a client must see as notifications
;; while the prompt is still being answered.
;; ---------------------------------------------------------------------------

(llm-register-format! 'acp-scripted
  (lambda (request)
    (let ((emit (assq 'on-event request)))
      (when emit
        ((cdr emit) (list 'text "Hel"))
        ((cdr emit) (list 'text "lo"))))
    (llm-message (list 'role 'assistant)
                 (list 'content (list (text-block "hello"))))))

;; ---------------------------------------------------------------------------
;; One document: the acp profile and the deployment's own facts.
;; No component row is written: the surface comes from the profile.
;; ---------------------------------------------------------------------------

(define document-path
  (string-append (or (getenv "TMPDIR") "/tmp") "/eutopia-acceptance-0.5.0.scm"))

(call-with-output-file document-path
  (lambda (port)
    (write '(eutopia
             (instance (name "acceptance-0.5.0") (role executor))
             (profile acp)
             (patch (component (id llm)
                               (config ((format acp-scripted)
                                        (endpoint "https://example.invalid/v1")
                                        (model "scripted"))))))
           port)))

(define (request id method . params)
  (string-append
   "{\"jsonrpc\":\"2.0\",\"id\":" (number->string id)
   ",\"method\":\"" method "\",\"params\":["
   (string-join (map (lambda (p) (string-append "\"" p "\"")) params) ",")
   "]}\n"))

(define (lines-of text)
  (string-split (string-trim-right text (integer->char 10)) (integer->char 10)))

;; Serve one connection over the profile's own protocol-acp service: the document is
;; assembled with the ports bound (the service captures the ports in force when it was
;; made), the harness's session source is provided on the root as `program` does, and the
;; service's own `serve` is called — no host, adapter or backend is built here.
(define (serve-script script)
  (let* ((in (open-input-string script))
         (out (open-output-string))
         (sessions (boot-sessions document-path)))
    (parameterize ((current-input-port in) (current-output-port out)
                   (current-event-sink (acp-notifier out)))
      (let* ((instance (assembly-load (list 'path document-path)))
             (root (assembly-instance-root instance)))
        (ctx-provide root 'sessions sessions)
        ((service-ref (ctx-ref root 'eutopia-protocol-acp) 'serve))))
    (get-output-string out)))

;; ---------------------------------------------------------------------------
;; Condition 1: an ACP client connects to an instance built from (profile acp),
;; opens a session, sends a prompt, receives a streamed reply and closes.
;; ---------------------------------------------------------------------------

(check-that "an ACP client opens a session, prompts, gets a streamed reply and closes"
  (let* ((text (serve-script
                (string-append (request 1 "session/start" "client-key")
                               (request 2 "session/prompt" "client-key" "a task")
                               (request 3 "session/close" "client-key"))))
         (lines (lines-of text))
         (notifications (filter (lambda (l) (string-contains l "session/update")) lines))
         (replies (filter (lambda (l) (string-contains l "\"id\"")) lines)))
    (and (= 3 (length replies))
         (string-contains text "\"id\":1")
         (string-contains text "\"id\":2")
         (string-contains text "\"id\":3")
         (not (string-contains text "\"error\""))
         (pair? notifications)
         (every (lambda (l) (not (string-contains l "\"id\""))) notifications)
         (string-contains (string-join notifications "") "Hel")
         (string-contains (string-join notifications "") "lo")
         ;; the stream arrived before the reply to the prompt, not after it
         (< (string-contains text "session/update")
            (string-contains text "\"id\":2"))
         #t)))

;; ---------------------------------------------------------------------------
;; Condition 2: a connection serves more than one task — a session persists and
;; a second prompt is answered on the same connection.
;; ---------------------------------------------------------------------------

(check-that "one connection serves a second prompt on the same session"
  (let* ((text (serve-script
                (string-append (request 1 "session/start" "client-key")
                               (request 2 "session/prompt" "client-key" "first")
                               (request 3 "session/prompt" "client-key" "second"))))
         (replies (filter (lambda (l) (string-contains l "\"id\"")) (lines-of text))))
    (and (= 3 (length replies))
         (string-contains text "\"id\":2")
         (string-contains text "\"id\":3")
         (not (string-contains text "\"error\""))
         #t)))

;; ---------------------------------------------------------------------------
;; Condition 3: the ACP surface is the product's — the host, the adapter, the
;; access row and the tool surface come from the profile.
;; ---------------------------------------------------------------------------

(check-that "the host, the adapter, the access row and the tool surface come from the profile"
  (let* ((instance (assembly-load (list 'path document-path)))
         (r (assembly-instance-root instance)))
    (and (ctx-ref r 'eutopia-protocol-host)
         (ctx-ref r 'eutopia-protocol-acp)
         (ctx-ref r 'eutopia-access)
         (ctx-ref r 'eutopia-tools)
         ;; the connection is the adapter the profile made, not one built here
         (assq 'adapter (cdr (ctx-ref r 'eutopia-protocol-acp)))
         #t)))

(check-that "the document names no component row besides its own facts"
  (let ((doc (call-with-input-file document-path read)))
    ;; (eutopia (instance ...) (profile acp) (patch ...)) — the patch names only the
    ;; model's configuration; every other row arrives from the profile.
    (let ((fields (cdr doc)))
      (and (memq 'profile (map car (filter pair? fields)))
           (every (lambda (f)
                    (memq (car f) '(instance profile patch)))
                  (filter pair? fields))
           #t))))

(format #t "~%~a passed, ~a failed~%" passed failed)
(exit (if (zero? failed) 0 1))
