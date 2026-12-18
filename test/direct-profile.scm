;;; The direct wire as a working surface — the harness's own protocol, served.
;;;
;;; Driven through the product's own entry: an instance document naming `(profile acp)`
;;; (whose bundle carries protocol-direct), `boot-serve` with `#:surface 'direct` to make
;;; the driver of the direct wire, then protocol.md's own method names over the connection.
;;; A scripted model keeps the run offline and free.

(use-modules (srfi srfi-1)
             (ice-9 format)
             (ice-9 ports)
             (eutopia service)
             (eutopia cordis)
             (eutopia assembly)
             (eutopia llm)
             (eutopia program))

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

(llm-register-format! 'direct-scripted
  (lambda (request)
    (let ((emit (assq 'on-event request)))
      (when emit
        ((cdr emit) (list 'text "Hel"))
        ((cdr emit) (list 'text "lo"))))
    (llm-message (list 'role 'assistant)
                 (list 'content (list (text-block "hello"))))))

(define document-path
  (string-append (or (getenv "TMPDIR") "/tmp") "/eutopia-direct-acceptance.scm"))

(call-with-output-file document-path
  (lambda (port)
    (write '(eutopia
             (instance (name "direct-acceptance") (role executor))
             (profile acp)
             (patch (component (id llm)
                               (config ((format direct-scripted)
                                        (endpoint "https://example.invalid/v1")
                                        (credential "super-secret")
                                        (model "scripted")
                                        (models (((id "scripted")
                                                  (provider "local")
                                                  (window 200000)
                                                  (label "Scripted")))))))))
           port)))

(define (call id method params)
  (string-append
   "{\"jsonrpc\":\"2.0\",\"id\":" (number->string id)
   ",\"method\":\"" method "\",\"params\":" params "}\n"))

(define (assq-ref alist key)
  (let ((p (assq key alist))) (and p (cadr p))))

(define (lines-of text)
  (string-split (string-trim-right text (integer->char 10)) (integer->char 10)))

(define (serve-script script)
  (let* ((in (open-input-string script))
         (out (open-output-string)))
    (parameterize ((current-input-port in) (current-output-port out))
      (let ((driver (boot-serve document-path 'direct)))
        (unless driver
          (error "the document declares no direct surface"))
        (driver)))
    (get-output-string out)))

(check-that "a direct client opens a session, prompts, streams a reply and closes"
  (let* ((text (serve-script
                (string-append
                 (call 1 "session/new" "{\"session\":\"client-key\"}")
                 (call 2 "session/prompt" "{\"session\":\"client-key\",\"text\":\"a task\"}")
                 (call 3 "session/close" "{\"session\":\"client-key\"}"))))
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
         ;; a text delta is a message update with seq and delta
         (string-contains (string-join notifications "") "\"kind\":\"message\"")
         (string-contains (string-join notifications "") "\"seq\":1")
         (string-contains (string-join notifications "") "Hel")
         (string-contains (string-join notifications "") "lo")
         ;; the stream arrived before the reply to the prompt
         (< (string-contains text "session/update")
            (string-contains text "\"id\":2"))
         #t)))

(check-that "the direct wire lists the sessions it has"
  (let* ((text (serve-script
                (string-append
                 (call 1 "session/new" "{\"session\":\"client-key\"}")
                 (call 2 "session/list" "{}")))))
    (and (string-contains text "\"id\":2")
         (string-contains text "\"internal\"")
         (not (string-contains text "\"error\""))
         #t)))


(check-that "session/models answers the deployment's model list"
  (let* ((text (serve-script (call 1 "session/models" "{}"))))
    (and (string-contains text "\"id\":1")
         (string-contains text "scripted")
         (string-contains text "\"provider\":\"local\"")
         (not (string-contains text "\"error\""))
         #t)))

(check-that "config/describe answers each component's configuration"
  (let* ((text (serve-script (call 1 "config/describe" "{}"))))
    (and (string-contains text "\"id\":1")
         (string-contains text "llm")
         (string-contains text "direct-scripted")
         (string-contains text "scripted")
         (not (string-contains text "\"error\""))
         #t)))

(check-that "config/set changes one field and the document keeps the rest"
  (let* ((before (serve-script (call 1 "config/describe" "{}")))
         (text (serve-script
                (string-append
                 (call 1 "config/set"
                       "{\"component\":\"llm\",\"field\":\"model\",\"value\":\"changed\"}")
                 (call 2 "config/describe" "{}"))))
         (doc (call-with-input-file document-path read)))
    (and (string-contains before "\"model\":\"scripted\"")
         (string-contains text "\"id\":1")
         (string-contains text "\"result\":\"changed\"")
         (string-contains text "\"model\":\"changed\"")
         (string-contains text "direct-scripted")
         (string-contains text "https://example.invalid/v1")
         ;; the document on disk changed one field and kept its other fields
         (equal? (let* ((entry (car (filter (lambda (e) (and (pair? e) (eq? (car e) 'component)))
                                           (cdr (assq 'patch (cdr doc))))))
                        (c (cadr (assq 'config (cdr entry)))))
                   (list (assq-ref c 'format) (assq-ref c 'endpoint) (assq-ref c 'model)))
                 '(direct-scripted "https://example.invalid/v1" "changed"))
         #t)))

(check-that "config/describe describes a credential without disclosing it"
  (let* ((text (serve-script (call 1 "config/describe" "{}"))))
    (and (string-contains text "\"credential\":\"set\"")
         (not (string-contains text "super-secret"))
         #t)))

(check-that "config/set refuses a component the document does not configure"
  (let* ((before (call-with-input-file document-path read))
         (text (serve-script
                (call 1 "config/set"
                      "{\"component\":\"nonesuch\",\"field\":\"model\",\"value\":\"x\"}"))))
    (and (string-contains text "\"error\"")
         (equal? before (call-with-input-file document-path read))
         #t)))

(format #t "~%~a passed, ~a failed~%" passed failed)
(exit (if (zero? failed) 0 1))
