;;; The direct wire as a working surface — the harness's own protocol, served.
;;;
;;; Driven through the product's own entry: an instance document naming `(profile acp)`
;;; (whose bundle carries protocol-direct), `boot-serve` with `#:surface 'direct` to make
;;; the driver of the direct wire, then protocol.md's own method names over the connection.
;;; A scripted model keeps the run offline and free.
;;;
;;; protocol.md §Transport: a message is one XML document; the method name is its element,
;;; `id` the only attribute, every parameter and every result field a child element. The
;;; first message on a connection is `hello`.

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

;;; A second model, and a second document: a task that runs a tool. protocol.md §Updates names
;;; `tool-call` and `result` as update kinds, and §Session says a prompt "streams messages and
;;; tool calls". A model that only streamed text could never show whether the wire carries them,
;;; so this model asks for one tool and the assertion below is written from the contract.

(define (tool-answer-of messages)
  "The text a tool result in MESSAGES carries, or #f when no tool has answered yet."
  (let loop ((ms messages))
    (cond ((null? ms) #f)
          ((eq? (message-role (car ms)) 'tool)
           (let find ((bs (message-content (car ms))))
             (cond ((null? bs) #f)
                   ((eq? (block-kind (car bs)) 'tool-result)
                    (let ((p (assq 'content (block-payload (car bs))))) (and p (cdr p))))
                   (else (find (cdr bs))))))
          (else (loop (cdr ms))))))

(llm-register-format! 'direct-tool-scripted
  (lambda (request)
    (let* ((messages (or (let ((p (assq 'messages request))) (and p (cdr p))) '()))
           (answer (tool-answer-of messages)))
      (if answer
          (llm-message (list 'role 'assistant)
                       (list 'content (list (text-block (string-append "got: " answer)))))
          (llm-message (list 'role 'assistant)
                       (list 'content
                             (list (tool-call-block
                                    (list 'id "call-1")
                                    (list 'name 'terminal)
                                    (list 'arguments (list (cons 'command "echo direct-marker")))))))))))

(define document-path
  (string-append (or (getenv "TMPDIR") "/tmp") "/eutopia-direct-acceptance.scm"))

;;; The document a task that runs a tool boots from: the web profile carries the tool
;;; surface, and the model entry is patched to the scripted format that asks for one call.
;;; The terminal's workspace is configured the way sandbox-acceptance configures it, so the
;;; command runs rather than being refused for having nowhere to write.
;; A previous run's saved conversation must not answer this run's tool request.
(define test-root
  (mkdtemp (string-append (or (getenv "TMPDIR") "/tmp") "/eutopia-direct-XXXXXX")))
(setenv "XDG_DATA_HOME" test-root)
(setenv "TMPDIR" test-root)

(define tool-workspace
  (let ((d (string-append (or (getenv "TMPDIR") "/tmp") "/eutopia-direct-tool-workspace")))
    (if (not (file-exists? d)) (mkdir d))
    d))

(define tool-document-path
  (string-append (or (getenv "TMPDIR") "/tmp") "/eutopia-direct-tool-acceptance.scm"))

(call-with-output-file tool-document-path
  (lambda (port)
    (write `(eutopia
             (instance (name "direct-tool-acceptance") (role executor))
             (profile web)
             (patch
              (component (id llm)
                         (config ((format direct-tool-scripted) (model "scripted")
                                  (endpoint "memory://") (window 200000))))
              (component (id tool-terminal)
                         (config ((workspace ,tool-workspace))))))
           port)))

(call-with-output-file document-path
  (lambda (port)
    (write '(eutopia
             (instance (name "direct-acceptance") (role executor))
             (profile acp)
             (patch (component (id access) (config ((marker "private-fixture"))))
                    (component (id llm)
                               (config ((format direct-scripted)
                                        (endpoint "https://example.invalid/v1")
                                        (credential "super-secret")
                                        (model "scripted")
                                        (models (((id "scripted")
                                                  (provider "local")
                                                  (window 200000)
                                                  (label "Scripted")))))))))
           port)))

;;; The wire, as protocol.md §Transport writes it: one complete XML document per message.

(define *namespace* "https://eutopia.harness/ui-protocol/v0.0.1")

(define (call id method children)
  "One XML document: METHOD's element, ID its only attribute, CHILDREN its content."
  (string-append "<" method " id=\"" id "\" xmlns=\"" *namespace* "\">"
                 children
                 "</" method ">"))

(define (hello)
  "The first message on a connection: the client's version, kind and capabilities."
  (call "20261219_a3f19c2b7c4d8e9f" "hello"
        (string-append "<protocol>0.0.1</protocol><kind>ui-server</kind>"
                       "<capabilities><item>streaming</item></capabilities>")))

(define (assq-ref alist key)
  (let ((p (assq key alist))) (and p (cadr p))))

(define (serve-script script)
  (let* ((in (open-input-string script))
         (out (open-output-string)))
    (parameterize ((current-input-port in) (current-output-port out))
      (let ((driver (boot-serve document-path 'direct)))
        (unless driver
          (error "the document declares no direct surface"))
        (driver)))
    (get-output-string out)))

(define (serve-tool-script script)
  "Serve SCRIPT against the document whose model runs a tool."
  (let* ((in (open-input-string script))
         (out (open-output-string)))
    (parameterize ((current-input-port in) (current-output-port out))
      (let ((driver (boot-serve tool-document-path 'web)))
        (unless driver
          (error "the document declares no direct surface"))
        (driver)))
    (get-output-string out)))

(check-that "a direct client opens a session, prompts, streams a reply and closes"
  (let* ((text (serve-script
                (string-append
                 (hello)
                 (call "20261219_0000000000000001" "session-new" "<session>client-key</session>")
                 (call "20261219_0000000000000002" "session-prompt"
                       "<session>client-key</session><text>a task</text>")
                 (call "20261219_0000000000000003" "session-close"
                       "<session>client-key</session>")))))
    (and
     ;; three replies, each carrying the id it answers
     (string-contains text "<session-new id=\"20261219_0000000000000001\"")
     (string-contains text "<session-prompt id=\"20261219_0000000000000002\"")
     (string-contains text "<session-close id=\"20261219_0000000000000003\"")
     (not (string-contains text "<error>"))
     ;; the stream: session-update elements, none carrying an id
     (string-contains text "<session-update ")
     (not (string-contains text "<session-update id="))
     ;; a text delta is a message update with seq and delta
     (string-contains text "<kind>message</kind>")
     (string-contains text "<seq>1</seq>")
     (string-contains text "Hel")
     (string-contains text "lo")
     ;; the stream arrived before the reply to the prompt
     (< (string-contains text "<session-update ")
        (string-contains text "<session-prompt id="))
     #t)))

(check-that "an off-shape id is refused, and the connection is not greeted by it"
  (let* ((text (serve-script
                (string-append (hello)
                               (call "not-an-id" "session-list" "")))))
    (and (string-contains text "<error>")
         (string-contains text "id is not")
         #t)))

(check-that "before hello, nothing else is accepted"
  (let* ((text (serve-script (call "20261219_0000000000000001" "session-list" ""))))
    (and (string-contains text "<error>")
         (string-contains text "hello first")
         #t)))

(check-that "the direct wire lists the sessions it has"
  (let* ((text (serve-script
                (string-append
                 (hello)
                 (call "20261219_0000000000000001" "session-new" "<session>client-key</session>")
                 (call "20261219_0000000000000002" "session-list" "")))))
    (and (string-contains text "<session-list id=\"20261219_0000000000000002\"")
         (string-contains text "<item>")
         (let* ((opened (string-contains text "<session-new id="))
                (start (and opened (string-contains text "<result>" opened)))
                (end (and start (string-contains text "</result>" start)))
                (listed (and end (string-contains text "<session-list id=" end))))
           (and listed (< (+ start 8) end)
                (string-contains text
                                 (string-append "<id>" (substring text (+ start 8) end) "</id>")
                                 listed)))
         (string-contains text "<state>")
         (string-contains text "<has_more>")
         (string-contains text "<last-activity>")
         (not (string-contains text "<error>"))
         #t)))

(check-that "session/models answers the deployment's model list"
  (let* ((text (serve-script
                (string-append (hello) (call "20261219_0000000000000001" "session-models" "")))))
    (and (string-contains text "<id>scripted</id>")
         (string-contains text "<provider>local</provider>")
         (not (string-contains text "<error>"))
         #t)))

(check-that "config/describe answers each component's configuration"
  (let* ((text (serve-script
                (string-append (hello)
                               (call "20261219_0000000000000001" "config-describe" "")))))
    (and (string-contains text "<id>llm</id>")
         (string-contains text "direct-scripted")
         (string-contains text "scripted")
         (not (string-contains text "<error>"))
         #t)))

(check-that "config/set changes one field and the document keeps the rest"
  (let* ((before (serve-script
                  (string-append (hello)
                                 (call "20261219_0000000000000001" "config-describe" ""))))
         (text (serve-script
                (string-append
                 (hello)
                 (call "20261219_0000000000000001" "config-set"
                       "<component>llm</component><field>model</field><value>changed</value>")
                 (call "20261219_0000000000000002" "config-describe" ""))))
         (doc (call-with-input-file document-path read)))
    (and (string-contains before "<model>scripted</model>")
         (string-contains text "<result>changed</result>")
         (string-contains text "<model>changed</model>")
         (string-contains text "direct-scripted")
         (string-contains text "https://example.invalid/v1")
         ;; the document on disk changed one field and kept its other fields
         (let* ((entry (find (lambda (e)
                               (and (pair? e)
                                    (eq? (car e) 'component)
                                    (let ((id (assq-ref (cdr e) 'id)))
                                      (and id
                                           (equal? (if (symbol? id) (symbol->string id) id)
                                                   "llm")))))
                             (cdr (assq 'patch (cdr doc)))))
                (c (and entry (let ((p (assq 'config (cdr entry)))) (and p (cadr p))))))
           (and c
                (equal? (list (assq-ref c 'format) (assq-ref c 'endpoint) (assq-ref c 'model))
                        '(direct-scripted "https://example.invalid/v1" "changed"))))
         #t)))

(check-that "config/describe describes a credential without disclosing it"
  (let* ((text (serve-script
                (string-append (hello)
                               (call "20261219_0000000000000001" "config-describe" "")))))
    (and (string-contains text "<credential>set</credential>")
         (not (string-contains text "super-secret"))
         #t)))

(check-that "settings neither describe nor write harness admission"
  (let* ((before (call-with-input-file document-path read))
         (text (serve-script
                (string-append
                 (hello)
                 (call "20261219_0000000000000001" "config-describe" "")
                 (call "20261219_0000000000000002" "config-set"
                       "<component>access</component><field>marker</field><value>x</value>")))))
    (and (string-contains text "<id>llm</id>")
         (not (string-contains text "private-fixture"))
         (not (string-contains text "<id>access</id>"))
         (string-contains text "<error>")
         (equal? before (call-with-input-file document-path read)))))

(check-that "config/set refuses a component the document does not configure"
  (let* ((before (call-with-input-file document-path read))
         (text (serve-script
                (string-append
                 (hello)
                 (call "20261219_0000000000000001" "config-set"
                       "<component>nonesuch</component><field>model</field><value>x</value>")))))
    (and (string-contains text "<error>")
         (equal? before (call-with-input-file document-path read))
         #t)))

;;; protocol.md §Updates: the four kinds are `message`, `tool-call`, `result` and `done`, and
;;; each carries the fields the table names. §Session: a prompt "streams messages and tool
;;; calls". §Transport: "Every step enters the session record on the server before it is
;;; pushed. The order a client sees matches the order of the record." A model that runs a tool
;;; therefore puts a tool-call update and a result update on the wire, between the assistant's
;;; text and the terminating done — not only in the history a later read answers.

(check-that "a turn that runs a tool streams a tool-call update and a result update"
  (let* ((text (serve-tool-script
                (string-append
                 (hello)
                 (call "20261219_0000000000000001" "session-new" "<session>tool-key</session>")
                 (call "20261219_0000000000000002" "session-prompt"
                       "<session>tool-key</session><text>run a command</text>")))))
    (let* ((call (string-contains text "<kind>tool-call</kind><id>call-1</id><name>terminal</name><arguments><command>echo direct-marker</command></arguments>"))
           (result (string-contains text "<kind>result</kind><id>call-1</id><status>ok</status><content>direct-marker\n</content>"))
           (reply (string-contains text "<role>assistant</role><text>got: direct-marker\n</text>"))
           (done (string-contains text "<kind>done</kind>"))
           (end (string-contains text "<session-prompt id=")))
      (and call result reply done end (< call result reply done end)
           (not (string-contains text "<kind>done</kind>" (+ 1 done)))
           (string-contains text "<state>concluded</state>" done end)
           #t))))

(check-that "the terminating update carries the state §Updates names, not a value"
  (let* ((text (serve-script
                (string-append
                 (hello)
                 (call "20261219_0000000000000001" "session-new" "<session>client-key</session>")
                 (call "20261219_0000000000000002" "session-prompt"
                       "<session>client-key</session><text>a task</text>")))))
    (and
     (string-contains text "<kind>done</kind>")
     (string-contains text "<state>concluded</state>")
     ;; §Updates names `state` (concluded, failed, cancelled) — a `value` child is not the
     ;; field the contract defines, and a client reading `state` would show nothing.
     (not (string-contains text "<kind>done</kind><value>"))
     #t)))

(format #t "~%~a passed, ~a failed~%" passed failed)
(exit (if (zero? failed) 0 1))
