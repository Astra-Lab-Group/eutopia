;;; The formats that speak over the network.
;;;
;;; model.md §What the built-in formats cost: "A format that speaks over the network needs a
;;; JSON reader and an HTTP client, and this repository does not carry them." Loading this
;;; module registers its formats; a deployment that registers only a format of its own never
;;; loads it and installs neither dependency.
;;;
;;; A format is a procedure from a request to a reply. The request carries what the entry
;;; said — endpoint, model, credential — plus the conversation and the tools. Two shapes are
;;; involved and only this module knows either: the harness's vocabulary (`(eutopia llm)`) and
;;; the wire. That is what makes changing a provider change no tool.

(define-module (eutopia llm formats)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-9)
  #:use-module (ice-9 format)
  #:use-module (eutopia llm)
  #:use-module (web client)
  #:use-module (web response)
  #:use-module (web uri)
  #:use-module (ice-9 rdelim)
  #:use-module (ice-9 iconv)
  #:use-module (json)
  #:export (chat-completion-request
            chat-completion-reply
            chat-completion-status
            chat-completion-format
            message->wire
            to-json))

;; ---------------------------------------------------------------------------
;; Status codes as the closed set model.md names
;; ---------------------------------------------------------------------------

;; model.md: "An error is one of a closed set — refused, rate-limited, context-too-long,
;; transport failure — never a provider's prose passed through." A status this table does not
;; name is a transport failure rather than a guess: the endpoint answered, and what it meant is
;; not something this layer can read.
(define (chat-completion-status code)
  (cond ((= code 429) 'rate-limited)
        ((and (>= code 400) (< code 500)) 'refused)
        ((= code 413) 'context-too-long)
        (else 'transport)))

;; ---------------------------------------------------------------------------
;; The request
;; ---------------------------------------------------------------------------

;; A key is looked up as either a symbol or a string: the request this module builds uses
;; symbols, and what the JSON reader hands back uses strings. One reader rather than two.
(define (field alist key)
  (let* ((name (if (symbol? key) (symbol->string key) key))
         (p (and (pair? alist)
                 (find (lambda (e)
                         (and (pair? e)
                              (let ((k (car e)))
                                (equal? (if (symbol? k) (symbol->string k) k) name))))
                       alist))))
    (and p (cdr p))))

;; model.md §Providers: `chat-completion` fixes the path `/chat/completions`, sends messages
;; with roles, and carries the credential in an `Authorization` header. Which path to send to is
;; part of what the format fixes, so the entry's endpoint travels here rather than being
;; assembled by the caller.
(define (chat-completion-request request)
  (let* ((endpoint (field request 'endpoint))
         (model (field request 'model))
         (credential (or (field request 'credential) ""))
         (messages (or (field request 'messages) '()))
         (tools (or (field request 'tools) '()))
         (auth-header (field request 'auth-header))
         (auth-query (field request 'auth-query))
         ;; model.md §Providers: "the placement follows the format unless the entry names one,
         ;; because vendors that speak one format disagree about the header." Three placements
         ;; cover the vendors in use: a query parameter, a named header, and the bearer default.
         (headers (cond (auth-query '())
                        (auth-header (list (cons (string->symbol auth-header) credential)))
                        (else (list (cons 'Authorization
                                          (string-append "Bearer " credential)))))))
    (list (cons 'uri (string-append endpoint "/chat/completions"
                                    (if auth-query
                                        (string-append "?" auth-query "=" credential)
                                        "")))
          (cons 'method 'POST)
          (cons 'headers (append (list (cons 'Content-Type "application/json")) headers))
          (cons 'body (append
                       (list (cons 'model model)
                             (cons 'messages (array (map message->wire messages))))
                       ;; An endpoint that receives `tools` at all expects an array; a request
                       ;; with no tools omits the field rather than sending a value that is not
                       ;; one. Sending `false` is a refusal, not a request without tools.
                       (if (null? tools)
                           '()
                           (list (cons 'tools (array (map tool->wire tools))))))))))

(define (tool-result->wire block)
  "A tool result as the wire wants it: the role, the call it answers, and what came back."
  (let* ((payload (block-payload block))
         (id (let ((p (and payload (assq 'id payload)))) (and p (cdr p))))
         (body (let ((p (and payload (assq 'content payload)))) (and p (cdr p)))))
    (list (cons "role" "tool")
          (cons "tool_call_id" id)
          (cons "content" (if (string? body) body (format #f "~a" body))))))

(define (tool-call->wire call)
  (list (cons 'id (field call 'id))
        (cons 'type "function")
        (cons 'function
              (list (cons 'name (symbol->string (field call 'name)))
                    (cons 'arguments (scm->json-string (field call 'arguments)))))))

(define (message->wire message)
  "MESSAGE as the wire's message object.

   The wire carries text as a string and a tool call as an entry of its own, so a message with a
   tool call carries `content: null` and the calls beside it. A tool result names the call it
   answers, because a provider that receives the result alone has nothing to attach it to. The
   block vocabulary is what this module translates; nothing above it sees either shape."
  (let* ((role (message-role message))
         (content (message-content message))
         (calls (filter (lambda (b) (and (block? b) (block-tool-call b))) content))
         (results (filter (lambda (b) (and (block? b) (eq? (block-kind b) 'tool-result))) content))
         (text (apply string-append (filter-map block-text content))))
    (cond ((eq? role 'tool)
           (tool-result->wire (car results)))
          ((null? calls)
           (list (cons 'role (symbol->string role))
                 (cons 'content text)))
          (else
           (list (cons 'role (symbol->string role))
                 (cons 'content #f)
                 (cons 'tool_calls (array (map tool-call->wire calls))))))))

(define (tool->wire tool)
  (list (cons 'type "function")
        (cons 'function
              (list (cons 'name (symbol->string (car tool)))
                    (cons 'description (field (cdr tool) 'description))
                    (cons 'parameters (field (cdr tool) 'parameters))))))

;; guile-json reads an object from an alist and an array from a vector, and it infers neither.
;; The request is written as a readable alist, so where an array is meant it is wrapped and this
;; turns the request into what the serialiser reads.
;;
;; The wrapper is a distinct record rather than a tagged list: a tag inside the data would make
;; the body unreadable to everything else, including a test that wants to look at it.
(define-record-type <json-array>
  (json-array items)
  json-array?
  (items json-array-items))

(define (array items)
  "ITEMS as an array rather than an object."
  (json-array items))

(define (key->string key)
  (cond ((string? key) key)
        ((symbol? key) (symbol->string key))
        (else (format #f "~a" key))))

(define (to-json value)
  (cond ((json-array? value)
         (list->vector (map to-json (json-array-items value))))
        ((and (pair? value) (list? value)
              (every (lambda (e) (and (pair? e) (symbol? (car e)))) value))
         ;; An alist whose keys are symbols is an object. guile-json takes an object from an
         ;; alist with string keys, so the keys are written out here — the one place a name
         ;; crosses from our vocabulary into the wire's.
         (map (lambda (p) (cons (key->string (car p)) (to-json (cdr p)))) value))
        ((pair? value) (list->vector (map to-json value)))
        (else value)))

;; A JSON array arrives as a vector; a reader that treats it as a list fails on the first
;; element. One accessor, so no place in this module has to remember which shape it has.
(define (as-list value)
  (cond ((vector? value) (vector->list value))
        ((list? value) value)
        (else '())))

;; ---------------------------------------------------------------------------
;; The reply
;; ---------------------------------------------------------------------------

;; model.md: "A message is a sequence of content blocks. A provider maps its wire format onto
;; these; nothing else in the harness sees a provider's shape."
(define (chat-completion-reply wire)
  (let* ((choices (as-list (field wire 'choices)))
         (first (and (pair? choices) (car choices)))
         (message (field first 'message))
         (text (field message 'content))
         (calls (field message 'tool_calls)))
    (llm-message
     (list 'role 'assistant)
     (list 'content
           (append
            (if (and text (string? text) (not (string-null? text)))
                (list (text-block text))
                '())
            (map (lambda (call)
                   (let ((fn (field call 'function)))
                     (tool-call-block
                      (list 'id (field call 'id))
                      (list 'name (string->symbol (field fn 'name)))
                      (list 'arguments (json-string->scm (field fn 'arguments))))))
                 (as-list calls)))))))

;; ---------------------------------------------------------------------------
;; The format, and the HTTP call around it
;; ---------------------------------------------------------------------------

;; ---------------------------------------------------------------------------
;; The stream
;; ---------------------------------------------------------------------------

;; model.md §Streaming and the reply: the endpoint answers an event stream unless the entry asks
;; otherwise. A reader that treats it as one document fails on the first line — the body begins
;; `data: `, and no key of a completion is at the top level.
(define (stream-line port)
  (let ((line (read-line port)))
    (cond ((eof-object? line) #f)
          ;; A blank line separates events and carries nothing.
          ((string-null? (string-trim-both line)) (stream-line port))
          ;; `event:` names the kind; `data: ` carries the payload. Only the payload is read.
          ((string-prefix? "data:" line)
           (string-trim-both (substring line 5)))
          (else (stream-line port)))))

(define (read-stream port)
  "The deltas the endpoint sent, in order, as parsed values."
  (let loop ((out '()))
    (let ((payload (stream-line port)))
      (cond ((not payload) (reverse out))
            ((string=? payload "[DONE]") (reverse out))
            (else (loop (cons (json-string->scm payload) out)))))))

;; A delta carries a piece of one choice: part of a text, or part of a tool call named by its
;; index. Assembling them is this module's work so the loop is given one message rather than a
;; sequence it would have to understand.
(define (assemble-deltas deltas)
  (let loop ((rest deltas) (text "") (calls '()))
    (cond
     ((null? rest)
      (llm-message
       (list 'role 'assistant)
       (list 'content
             (append
              (if (string-null? text) '() (list (text-block text)))
              (map (lambda (c)
                     (tool-call-block
                      (list 'id (car c))
                      (list 'name (string->symbol (cdr c)))
                      (list 'arguments '())))
                   (reverse calls))))))
     (else
      (let* ((choices (as-list (field (car rest) 'choices)))
             (delta (field (car choices) 'delta))
             (piece (or (field delta 'content) ""))
             (call-deltas (as-list (field delta 'tool_calls))))
        (loop (cdr rest)
              (string-append text piece)
              (fold (lambda (tc acc)
                      (let* ((fn (field tc 'function))
                             (name (field fn 'name))
                             (id (field tc 'id)))
                        (cond ((and id name) (cons (cons id name) acc))
                              (else acc))))
                    calls
                    call-deltas)))))))

;; ---------------------------------------------------------------------------
;; The format, and the HTTP call around it
;; ---------------------------------------------------------------------------

(define (chat-completion-format request)
  ;; The whole exchange happens here so the loop sees one reply or one failure, exactly as it
  ;; does for a format that answers from memory.
  (let* ((prepared (chat-completion-request request))
         (uri (field prepared 'uri))
         (body (field prepared 'body))
         (streaming? (not (eq? (field request 'stream) 'no)))
         (timeout (or (field request 'timeout) 120)))
    (catch #t
      (lambda ()
        (let ((response (http-request uri
                                      #:method 'POST
                                      #:headers (field prepared 'headers)
                                      ;; A string body makes this client add `Content-Type: text/plain`
                                      ;; of its own, and it does not merge with the header the
                                      ;; request already carries — the endpoint reads the first
                                      ;; one and refuses the request. A bytevector is sent as it
                                      ;; is, so the header this module states is the one sent.
                                      #:body (string->bytevector
                                              (scm->json-string (to-json body)) "utf-8")
                                      #:streaming? streaming?)))
          (cond
           ((not (= 200 (response-code response)))
            ;; The body carries why. It is read whether or not it is a document, because a
            ;; refusal that says nothing is the one thing this layer cannot work from.
            (make-failure (chat-completion-status (response-code response))
                          (format #f "the endpoint answered ~a: ~a"
                                  (response-code response)
                                  (let ((p (response-body-port response)))
                                    (if p
                                        (catch #t (lambda () (read-string p))
                                               (lambda (k . a) "(no readable body)"))
                                        "(no body)")))))
           (streaming?
            (assemble-deltas (read-stream (response-body-port response))))
           (else
            (chat-completion-reply
             (json-string->scm (read-string (response-body-port response))))))))
      (lambda (key . args)
        (make-failure 'transport (format #f "~a: ~a" key args))))))

;; Registering is what loading this module does, so a deployment that uses a scripted format
;; pays neither the JSON reader nor the HTTP client.
(llm-register-format! 'chat-completion chat-completion-format)
