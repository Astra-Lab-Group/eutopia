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
            read-stream
            stream-finished?
            responses-request responses-reply
            anthropic-request anthropic-reply
            google-request google-reply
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

;; guile-json reads JSON `null` into the symbol `null`, not #f — and a symbol is truthy in
;; Scheme, so `(or (field delta 'content) "")` keeps it and the next `string-append` dies with
;; `(string null)`. Every OpenAI-compatible stream carries `"content": null` (the first chunk
;; and the keepalives), so this is the common case, not an edge. A field that is meant to be a
;; string is read through here.
(define (json-string value)
  "VALUE as a string: a JSON null (the symbol `null') and #f are empty."
  (cond ((string? value) value)
        ((eq? value 'null) "")
        ((eq? value #f) "")
        (else (format #f "~a" value))))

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
                       ;; model.md §Streaming: the format reads the reply as a stream unless the
                       ;; entry says `no`, so the request asks for one. The two have to agree:
                       ;; an endpoint that was not asked to stream still answers
                       ;; `text/event-stream` here, but without a `charset` parameter, and
                       ;; Guile's HTTP client then decodes `text/*` as ISO-8859-1 — every
                       ;; UTF-8 byte of a non-ASCII reply becomes one Latin-1 character before
                       ;; any reader below can disagree. Asking also gets `charset=utf-8`.
                       (if (eq? (field request 'stream) 'no)
                           '()
                           (list (cons 'stream #t)))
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
  ;; The arguments travel as a JSON *string* the provider parses.  to-json is what turns
  ;; our alists and lists into objects and arrays guile-json can write: a nested argument
  ;; — patch's `replacements`, a list of objects — is not something scm->json-string reads
  ;; on its own (it expects the shapes to-json produces).
  (list (cons 'id (field call 'id))
        (cons 'type "function")
        (cons 'function
              (list (cons 'name (symbol->string (field call 'name)))
                    (cons 'arguments (scm->json-string (to-json (field call 'arguments))))))))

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
           ;; The wire carries text as a string and a tool call as an entry of its own, so a
           ;; message with a tool call carries `content: null` and the calls beside it.
           ;; `'null` is guile-json's JSON null; #f would reach the wire as `false`.
           (list (cons 'role (symbol->string role))
                 (cons 'content 'null)
                 (cons 'tool_calls (array (map (lambda (b) (tool-call->wire (block-tool-call b)))
                                               calls))))))))

;; ---------------------------------------------------------------------------
;; A declaration's parameters, as the schema the wire reads
;; ---------------------------------------------------------------------------

;; registry.md §A tool is a declaration: a tool's `parameters` are written in the harness's
;; own schema language — `(object (path string) (limit integer))`, what the `object` form
;; builds, or an alist `'((name . string))`. The wire carries JSON Schema, and sending the
;; declaration's list unchanged puts `["object", [["command", ["string"]]]]` on it: not a
;; schema any model can read, so the model invents placeholder arguments and every call is
;; refused as an invalid argument. Every format's tool builder goes through here.

(define (schema-type type)
  "TYPE as the JSON Schema type name a model reads, or #f when it is not one we know."
  (cond ((eq? type 'string) "string")
        ((eq? type 'integer) "integer")
        ((eq? type 'number) "number")
        ((eq? type 'boolean) "boolean")
        ((eq? type 'list) "array")
        ;; A symbol crosses the wire as its name, so the model is asked for a string.
        ((eq? type 'symbol) "string")
        (else #f)))

(define (fields-list? x)
  "Whether X is a list of declared fields: every element a pair named by a symbol."
  (and (list? x) (pair? x)
       (every (lambda (f) (and (pair? f) (symbol? (car f)))) x)))

(define (parameter-fields params)
  "The fields of a declaration's parameters: `((path string) ...)`."
  (cond
   ((and (pair? params) (eq? (car params) 'object))
    ;; `(object (path string))` built by the `object` form is
    ;; `(object ((path string)))`: the fields sit in a one-element list. A hand-written
    ;; `(object (path string))` has the field directly, and `(object)` has none, so the
    ;; shape is decided by what the list holds rather than by its length.
    (let ((body (cdr params)))
      (cond ((fields-list? body) body)
            ((and (pair? body) (fields-list? (car body))) (car body))
            (else '()))))
   ((fields-list? params) params)
   (else '())))

(define (parameter-properties params)
  "PARAMS as a JSON Schema `properties` alist: one entry per declared field."
  (filter-map
   (lambda (f)
     (and (pair? f)
          (let* ((name (car f))
                 (declared (cond ((not (pair? (cdr f))) (cdr f))
                                 ((null? (cddr f)) (cadr f))
                                 (else (cdr f))))
                 (type (schema-type (cond ((pair? declared) (car declared))
                                          (else declared)))))
            (and (symbol? name)
                 (cons name (if type (list (cons 'type type)) '()))))))
   (parameter-fields params)))

(define (parameter-schema params)
  "PARAMS as the JSON Schema object the wire reads."
  (list (cons 'type "object")
        (cons 'properties (parameter-properties params))))

(define (tool-name-string tool)
  "A declaration's name as a string: a declaration is keyed, not a pair."
  (let ((name (field tool 'name)))
    (cond ((symbol? name) (symbol->string name))
          ((string? name) name)
          (else ""))))

(define (tool-description tool)
  "A declaration's description, never #f: the wire's field is a string."
  (or (field tool 'description) ""))

(define (tool->wire tool)
  ;; A declaration is an alist — what a surface's `schemas` publishes: name, description and
  ;; parameters. The wire carries exactly those three; the rest of a declaration (result,
  ;; when, timeout-ms, execute) is the registry's own and is not a wire field. The name is
  ;; read through `field`, not `(car tool)`: a declaration is keyed, not a pair.
  (list (cons 'type "function")
        (cons 'function
              (list (cons 'name (tool-name-string tool))
                    (cons 'description (tool-description tool))
                    (cons 'parameters (parameter-schema (field tool 'parameters)))))))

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
              (every (lambda (e) (and (pair? e)
                                      (or (symbol? (car e)) (string? (car e)))))
                     value))
         ;; An alist whose keys are names — a symbol from our vocabulary, a string from a
         ;; builder that wrote the wire's names directly — is an object. guile-json takes an
         ;; object from an alist with string keys, so the keys are written out here — the one
         ;; place a name crosses from our vocabulary into the wire's.
         (map (lambda (p) (cons (key->string (car p)) (to-json (cdr p)))) value))
        ((pair? value) (list->vector (map to-json value)))
        (else value)))

;; A JSON array arrives as a vector; a reader that treats it as a list fails on the first
;; element. One accessor, so no place in this module has to remember which shape it has.
(define (as-list value)
  (cond ((vector? value) (vector->list value))
        ((list? value) value)
        (else '())))

;; The accumulated argument string as the association list the model produced.
;;
;; `json-string->scm` answers **string** keys (`(("command" . "ls"))`), and every tool reads its
;; arguments with `assq` on a symbol (`(assq 'command arguments)`), so a call whose keys stayed
;; strings reaches the executor with every field it looks up absent — the terminal tool reads
;; `command` and gets `#f`. The keys are symbols here, the shape registry.md writes:
;; `(arguments ((command . "echo hi")))`. A nested object is converted the same way, and an
;; array (a vector from the reader) becomes a list, because a tool reading `replacements` or
;; `choices` expects the list shape the rest of the harness uses.
;;
;; A call whose arguments never arrived parses to the empty list, which is what a tool with no
;; required arguments takes; a string that is not JSON is passed as it came, which is what the
;; non-streaming reader does with `json-string->scm` too.
(define (arguments-of text)
  (if (or (not (string? text)) (string-null? text))
      '()
      (catch #t
        (lambda () (arguments-keys->symbols (json-string->scm text)))
        (lambda (key . args) text))))

(define (arguments-keys->symbols value)
  "VALUE as the harness reads it: object keys are symbols, arrays are lists."
  (cond ((vector? value) (map arguments-keys->symbols (vector->list value)))
        ((and (pair? value) (list? value)
              (every (lambda (e) (and (pair? e) (string? (car e)))) value))
         (map (lambda (p) (cons (string->symbol (car p))
                                (arguments-keys->symbols (cdr p))))
              value))
        ((pair? value) (cons (arguments-keys->symbols (car value))
                             (arguments-keys->symbols (cdr value))))
        (else value)))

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
                      (list 'arguments (arguments-of (field fn 'arguments))))))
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

;; A parsed delta carries a piece of one choice: part of a text, or part of a tool call. This
;; module is what knows the wire, so it is what turns a delta into an event of the harness's
;; own vocabulary; the caller that renders tokens as they arrive sees these, not the wire.
;;
;; A provider ends the stream with a chunk that carries the counts it made for the call and no
;; choice at all (`"choices": []`, `"usage": {...}`). The counts are reported, never inferred
;; (model.md §Usage): a chunk with no usage field says nothing, and says it as no event rather
;; than as a zero. `prompt` and `completion` are the wire's `prompt_tokens` and
;; `completion_tokens`; `cache-read` is only present when the provider reported a cache count —
;; `cached_tokens` inside `prompt_tokens_details` (the OpenAI-compatible shape), or
;; `prompt_cache_hit_tokens` (the DeepSeek-shaped one).
(define (usage-event delta)
  "The usage event DELTA carries, or #f when it carries no count."
  (let ((usage (field delta 'usage)))
    (and (pair? usage)
         (let* ((in (field usage 'prompt_tokens))
                (out (field usage 'completion_tokens))
                (details (field usage 'prompt_tokens_details))
                (cached (or (and (pair? details) (field details 'cached_tokens))
                            (field usage 'prompt_cache_hit_tokens))))
           (and (number? in) (number? out)
                (llm-usage (list 'prompt in) (list 'completion out)
                           (if (number? cached) (list 'cache-read cached) '())))))))

(define (delta-event delta)
  "The harness event DELTA carries, or #f when it carries nothing to show."
  (let* ((choices (as-list (field delta 'choices)))
         (piece (and (pair? choices) (field (field (car choices) 'delta) 'content)))
         (usage (and (not (pair? choices)) (usage-event delta))))
    (cond ((string? piece) (and (not (string-null? piece)) (list 'text piece)))
          (usage usage)
          (else #f))))

(define* (read-stream port #:optional (emit #f))
  "The deltas the endpoint sent, in order, as parsed values. EMIT, when given, is called with
each event as that delta arrives — during the read, not after it, which is what lets a surface
show text while the model is still producing it.

Two values are answered: the deltas, and whether the stream said it was done — the `[DONE]`
sentinel an OpenAI-compatible endpoint writes last. A stream that stops at end of input
without that sentinel was cut, not finished, and the caller can tell the two apart."
  (let loop ((out '()))
    (let ((payload (stream-line port)))
      (cond ((not payload) (values (reverse out) #f))
            ((string=? payload "[DONE]") (values (reverse out) #t))
            (else
             (let ((delta (json-string->scm payload)))
               (let ((event (and emit (delta-event delta))))
                 (when event (emit event)))
               (loop (cons delta out))))))))

;; model.md §Streaming: a stream says why it stopped — the last chunk carries a
;; `finish_reason` (`stop`, `length`, `tool_calls`, …). A stream that ends without one, and
;; without the `[DONE]` sentinel, was cut: an upstream timeout closed the connection mid
;; generation. Assembling what arrived so far would turn that into an empty — or partial —
;; reply that the loop records as a normal conclusion ("concluded"), which is a lie about
;; what happened. It is a transport failure, the kind the closed set names for exactly this.
(define (stream-finished? deltas done?)
  "Whether the stream finished: the [DONE] sentinel, or a chunk naming a finish_reason."
  (or done?
      (any (lambda (delta)
             (let ((choices (as-list (field delta 'choices))))
               (any (lambda (choice)
                      (let ((reason (field choice 'finish_reason)))
                        (and reason (not (eq? reason 'null)) #t)))
                    choices)))
           deltas)))

;; A delta carries a piece of one choice: part of a text, or part of a tool call named by its
;; index. Assembling them is this module's work so the loop is given one message rather than a
;; sequence it would have to understand.
;;
;; A streamed tool call arrives in pieces: the first delta carries the call's `index`, its
;; `id` and the function's `name`; the arguments are a JSON *string* that is split across
;; deltas and must be concatenated by index before it is parsed. A delta that only carries
;; more arguments has no `id` and no `name` — dropping it (or hard-coding the arguments to
;; `'()`) leaves the loop with a call whose arguments are empty, and a tool that reads its
;; arguments then fails with nothing to say. The argument string is parsed once, at the end,
;; the way the non-streaming reader does (`json-string->scm`), so both paths agree.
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
                     ;; The accumulator's tuple is `(index id name args)`.
                     (let ((id (cadr c))
                           (name (caddr c))
                           (args (cadddr c)))
                       (tool-call-block
                        (list 'id id)
                        (list 'name (string->symbol name))
                        (list 'arguments (arguments-of args)))))
                   (reverse calls))))))
     (else
      (let ((choices (as-list (field (car rest) 'choices))))
        ;; A provider may end the stream with a usage chunk whose `choices` is empty — the
        ;; token counts ride on that chunk, and `(car choices)` there is `(car '())`. Skip a
        ;; chunk that carries no choice; the same guard delta-event already makes.
        (if (null? choices)
            (loop (cdr rest) text calls)
            (let* ((delta (field (car choices) 'delta))
                   (piece (json-string (field delta 'content)))
                   (call-deltas (as-list (field delta 'tool_calls))))
              (loop (cdr rest)
                    (string-append text piece)
                    (fold (lambda (tc acc)
                            ;; One call accumulates as `(index id name args)`, and a delta
                            ;; may carry only some of the fields — a later one brings more
                            ;; of `arguments` and nothing else.  A delta that carries an
                            ;; `id` opens a call of its own even when its index repeats one
                            ;; already seen: an OpenAI-compatible gateway that re-serialises
                            ;; a stream restarts `index` at 0 for the next call.  Keying by
                            ;; index alone merged two calls into one, and a trailing
                            ;; argument delta under an index no call opened then became a
                            ;; nameless call that `string->symbol` refused.
                            (let* ((index (field tc 'index))
                                   (fn (field tc 'function))
                                   (name (field fn 'name))
                                   (id (field tc 'id))
                                   (args (field fn 'arguments))
                                   (at (or (and (number? index) index) 0))
                                   (found (cond (id (find (lambda (e) (equal? (cadr e) id)) acc))
                                                (else (find (lambda (e) (equal? (car e) at)) acc)))))
                              (cond
                               ;; a stray argument delta for an index no call opened: skip
                               ;; it rather than make it a nameless call
                               ((and (not found) (not id) (not name)) acc)
                               (else
                                (cons (list at
                                            (or id (and found (cadr found)))
                                            (or name (and found (caddr found)))
                                            (string-append (if found (cadddr found) "")
                                                           (json-string args)))
                                      (if found
                                          (filter (lambda (e) (not (eq? e found))) acc)
                                          acc))))))
                          calls
                          call-deltas)))))))))

;; ---------------------------------------------------------------------------
;; The format, and the HTTP call around it
;; ---------------------------------------------------------------------------

;; model.md §Streaming: the wire is UTF-8, and SSE is specified to be UTF-8 whatever the
;; response's `Content-Type` says. Guile's HTTP client decodes a `text/*` body whose header
;; carries no `charset` as ISO-8859-1 — the HTTP default — so the bytes are already wrong by
;; the time `read-line` returns, and no reader below could tell. The encoding is set here
;; rather than trusted to a header an endpoint may omit; an endpoint that does send
;; `charset=utf-8` is told the same thing it was told before.
(define (utf8-port port)
  "PORT decoded as UTF-8, or #f when PORT is #f."
  (and port
       (catch #t (lambda () (set-port-encoding! port "utf-8")) (lambda _ #f))
       port))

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
                                  (let ((p (utf8-port (response-body-port response))))
                                    (if p
                                        (catch #t (lambda () (read-string p))
                                               (lambda (k . a) "(no readable body)"))
                                        "(no body)")))))
           (streaming?
            ;; model.md §Streaming: a call returns two values, the reply and the events the
            ;; format produced. The loop binds only the reply; a surface asks for both.
            (call-with-values
                (lambda ()
                  (read-stream (utf8-port (response-body-port response))
                               (field request 'on-event)))
              (lambda (deltas done?)
                ;; model.md §Streaming: the stream says why it stopped — a chunk names a
                ;; finish_reason and the wire ends with [DONE]. A stream that stops without
                ;; either was cut mid-generation (an upstream timeout closes the connection);
                ;; assembling what arrived would record a normal conclusion for a turn that
                ;; never finished. It is a transport failure.
                (if (stream-finished? deltas done?)
                    (let ((reply (assemble-deltas deltas)))
                      (values reply (map delta-event deltas)))
                    (make-failure 'transport
                                  "the stream ended without a finish_reason: the connection was cut mid-generation")))))
           (else
            (values (chat-completion-reply
                     (json-string->scm
                      (read-string (utf8-port (response-body-port response)))))
                    '())))))
      (lambda (key . args)
        (make-failure 'transport (format #f "~a: ~a" key args))))))

;; ---------------------------------------------------------------------------
;; The other three wire shapes
;; ---------------------------------------------------------------------------
;;
;; Each has a builder and a reader. They are functions of data, which is what lets the shapes be
;; checked against model.md without an endpoint: the release notes say these three were verified
;; in simulation, and this is the simulation.

(define (system-text messages)
  "The system messages joined, or #f. Two of the three shapes carry it outside the conversation."
  (let ((texts (filter-map (lambda (m)
                             (and (eq? (message-role m) 'system)
                                  (apply string-append
                                         (filter-map block-text (message-content m)))))
                           messages)))
    (and (pair? texts) (apply string-append texts))))

(define (conversation messages)
  "The messages that are part of the conversation: not the system prompt."
  (filter (lambda (m) (not (eq? (message-role m) 'system))) messages))

(define (result-of block)
  "A tool-result block's identifier and text."
  (let* ((payload (and block (block-payload block)))
         (id (let ((p (and payload (assq 'id payload)))) (and p (cdr p))))
         (text (let ((p (and payload (assq 'content payload)))) (and p (cdr p)))))
    (cons id (if (string? text) text (format #f "~a" text)))))

(define (results-in message)
  (filter (lambda (b) (and (block? b) (eq? (block-kind b) 'tool-result)))
          (message-content message)))

(define (calls-in message)
  (filter (lambda (b) (and (block? b) (block-tool-call b))) (message-content message)))

;; --- responses ------------------------------------------------------------

(define (responses-request request)
  (let* ((endpoint (field request 'endpoint))
         (model (field request 'model))
         (credential (or (field request 'credential) ""))
         (messages (or (field request 'messages) '()))
         (tools (or (field request 'tools) '())))
    (list (cons 'uri (string-append endpoint "/responses"))
          (cons 'method 'POST)
          (cons 'headers (list (cons 'Content-Type "application/json")
                               (cons 'Authorization (string-append "Bearer " credential))))
          (cons 'body
                (append (list (cons 'model model)
                              (cons 'input (array (map message->responses messages))))
                        (if (null? tools)
                            '()
                            (list (cons 'tools (array (map tool->responses tools))))))))))

(define (message->responses message)
  (let ((role (message-role message))
        (calls (calls-in message))
        (results (results-in message))
        (text (apply string-append (filter-map block-text (message-content message)))))
    (cond
     ((eq? role 'tool)
      (let* ((r (result-of (car results)))
             (id (car r)) (body (cdr r)))
        (list (cons "type" "function_call_output")
              (cons "call_id" id)
              (cons "output" body))))
     ((pair? calls)
      ;; A call is an item of its own in this shape, beside the message that asked for it.
      (list (cons "type" "function_call")
            (cons "call_id" (field (block-tool-call (car calls)) 'id))
            (cons "name" (symbol->string (field (block-tool-call (car calls)) 'name)))
            (cons "arguments"
                  (scm->json-string (field (block-tool-call (car calls)) 'arguments)))))
     (else
      (list (cons "role" (symbol->string role))
            (cons "content" text))))))

(define (tool->responses tool)
  (list (cons "type" "function")
        (cons "name" (tool-name-string tool))
        (cons "description" (tool-description tool))
        (cons "parameters" (parameter-schema (field tool 'parameters)))))

(define (responses-reply wire)
  (let* ((output (as-list (field wire 'output)))
         (texts (apply append
                       (map (lambda (item)
                              (filter (lambda (s) (not (string-null? s)))
                                      (map (lambda (part) (json-string (field part 'text)))
                                           (as-list (field item 'content)))))
                            (filter (lambda (i) (equal? (field i 'type) "message")) output)))))
    (llm-message (list 'role 'assistant)
                 (list 'content (if (null? texts) '()
                                    (list (text-block (apply string-append texts))))))))

;; --- anthropic ------------------------------------------------------------

(define (anthropic-request request)
  (let* ((endpoint (field request 'endpoint))
         (model (field request 'model))
         (credential (or (field request 'credential) ""))
         (messages (or (field request 'messages) '()))
         (tools (or (field request 'tools) '()))
         (auth-header (field request 'auth-header))
         (system (system-text messages)))
    (list (cons 'uri (string-append endpoint "/messages"))
          (cons 'method 'POST)
          (cons 'headers
                (append (list (cons 'Content-Type "application/json")
                              (cons 'anthropic-version "2023-06-01"))
                        (if auth-header
                            (list (cons (string->symbol auth-header) credential))
                            (list (cons 'x-api-key credential)))))
          (cons 'body
                (append (list (cons 'model model)
                              (cons 'max_tokens 4096)
                              (cons 'messages (array (map message->anthropic
                                                          (conversation messages)))))
                        (if system (list (cons 'system system)) '())
                        (if (null? tools)
                            '()
                            (list (cons 'tools (array (map tool->anthropic tools))))))))))

(define (message->anthropic message)
  (let ((role (message-role message))
        (calls (calls-in message))
        (results (results-in message))
        (text (apply string-append (filter-map block-text (message-content message)))))
    (cond
     ((eq? role 'tool)
      (let* ((r (result-of (car results))) (id (car r)) (body (cdr r)))
        (list (cons 'role "user")
              (cons 'content (array (list (list (cons "type" "tool_result")
                                                (cons "tool_use_id" id)
                                                (cons "content" body))))))))
     ((eq? role 'assistant)
      (list (cons 'role "assistant")
            (cons 'content
                  (array (append
                          (if (string-null? text) '()
                              (list (list (cons "type" "text") (cons "text" text))))
                          (map (lambda (b)
                                 (let ((c (block-tool-call b)))
                                   (list (cons "type" "tool_use")
                                         (cons "id" (field c 'id))
                                         (cons "name" (symbol->string (field c 'name)))
                                         (cons "input" (field c 'arguments)))))
                               calls))))))
     (else
      (list (cons 'role "user")
            (cons 'content (array (list (list (cons "type" "text")
                                              (cons "text" text))))))))))

(define (tool->anthropic tool)
  (list (cons 'name (tool-name-string tool))
        (cons 'description (tool-description tool))
        (cons 'input_schema (parameter-schema (field tool 'parameters)))))

(define (anthropic-reply wire)
  (let* ((blocks (as-list (field wire 'content)))
         (texts (filter-map (lambda (b) (and (equal? (field b 'type) "text")
                                             (let ((s (json-string (field b 'text))))
                                               (and (not (string-null? s)) s))))
                            blocks))
         (calls (filter-map (lambda (b)
                              (and (equal? (field b 'type) "tool_use")
                                   (tool-call-block
                                    (list 'id (field b 'id))
                                    (list 'name (string->symbol (field b 'name)))
                                    (list 'arguments (arguments-keys->symbols (field b 'input))))))
                            blocks)))
    (llm-message (list 'role 'assistant)
                 (list 'content (append
                                 (if (null? texts) '()
                                     (list (text-block (apply string-append texts))))
                                 calls)))))

;; --- google ---------------------------------------------------------------

(define (google-request request)
  (let* ((endpoint (field request 'endpoint))
         (model (field request 'model))
         (credential (or (field request 'credential) ""))
         (messages (or (field request 'messages) '()))
         (tools (or (field request 'tools) '()))
         (system (system-text messages)))
    (list (cons 'uri (string-append endpoint "/models/" model
                                    ":generateContent?key=" credential))
          (cons 'method 'POST)
          (cons 'headers (list (cons 'Content-Type "application/json")))
          (cons 'body
                (append (list (cons 'contents (array (map message->google
                                                          (conversation messages)))))
                        (if system
                            (list (cons 'systemInstruction
                                        (list (cons 'parts (array (list (list (cons 'text system))))))))
                            '())
                        (if (null? tools)
                            '()
                            (list (cons 'tools (array (list (list (cons 'functionDeclarations
                                                                        (array (map tool->google tools))))))))))))))

(define (message->google message)
  (let ((role (message-role message))
        (calls (calls-in message))
        (results (results-in message))
        (text (apply string-append (filter-map block-text (message-content message)))))
    (if (eq? role 'tool)
        (let* ((r (result-of (car results)))
               (body (cdr r)))
          (list (cons 'role "user")
                (cons 'parts
                      (array
                       (list (list (cons 'functionResponse
                                         (list (cons 'name "tool")
                                               (cons 'response
                                                     (list (cons 'result body)))))))))))
        (list (cons 'role (if (eq? role 'assistant) "model" "user"))
              (cons 'parts
                    (array
                     (append
                      (if (string-null? text)
                          '()
                          (list (list (cons 'text text))))
                      (map (lambda (b)
                             (let ((c (block-tool-call b)))
                               (list (cons 'functionCall
                                           (list (cons 'name
                                                       (symbol->string (field c 'name)))
                                                 (cons 'args (field c 'arguments)))))))
                           calls))))))))

(define (tool->google tool)
  (list (cons 'name (tool-name-string tool))
        (cons 'description (tool-description tool))
        (cons 'parameters (parameter-schema (field tool 'parameters)))))

(define (google-reply wire)
  (let* ((candidates (as-list (field wire 'candidates)))
         (content (and (pair? candidates) (field (car candidates) 'content)))
         (parts (as-list (and content (field content 'parts))))
         (texts (filter-map (lambda (p) (let ((s (json-string (field p 'text))))
                                          (and (not (string-null? s)) s)))
                            parts))
         (calls (filter-map (lambda (p)
                              (let ((fc (field p 'functionCall)))
                                (and fc
                                     (tool-call-block
                                      (list 'id (or (field fc 'name) "call"))
                                      (list 'name (string->symbol (field fc 'name)))
                                      (list 'arguments (arguments-keys->symbols (field fc 'args)))))))
                            parts)))
    (llm-message (list 'role 'assistant)
                 (list 'content (append
                                 (if (null? texts) '()
                                     (list (text-block (apply string-append texts))))
                                 calls)))))

;; A POST of a prepared request, decoded by REPLY. Status codes become the closed set this
;; layer names, and a body that says why is carried into the failure: a refusal with no detail is
;; the one thing that cannot be worked from.
;; `http-request` answers two values: the response and the body. Without streaming the body is
;; a string already; with it, a port. A reader that assumes the port and gets the string is
;; reading `#f`, which is what an auto-probe reported as a wrong-type argument rather than as a
;; format that answered.
(define (body-text body)
  (cond ((port? body) (read-string (utf8-port body)))
        ((string? body) body)
        ;; A response the client does not decode as text arrives as bytes; the wire is UTF-8.
        (else (catch #t
                (lambda () (bytevector->string body "utf-8"))
                (lambda (key . args) "(no readable body)")))))

(define (post-json prepared reply)
  (catch #t
    (lambda ()
      (call-with-values
          (lambda ()
            (http-request (field prepared 'uri)
                          #:method 'POST
                          #:headers (field prepared 'headers)
                          #:body (string->bytevector
                                  (scm->json-string (to-json (field prepared 'body)))
                                  "utf-8")
                          #:streaming? #f))
        (lambda (response body)
          (if (= 200 (response-code response))
              (reply (json-string->scm (body-text body)))
              (make-failure (chat-completion-status (response-code response))
                            (format #f "the endpoint answered ~a: ~a"
                                    (response-code response)
                                    (body-text body)))))))
    (lambda (key . args)
      (make-failure 'transport (format #f "~a: ~a" key args)))))

;; Registering is what loading this module does, so a deployment that uses a scripted format
;; pays neither the JSON reader nor the HTTP client.
(llm-register-format! 'chat-completion chat-completion-format)
(llm-register-format! 'responses (lambda (request)
                                   (post-json (responses-request request) responses-reply)))
(llm-register-format! 'anthropic (lambda (request)
                                   (post-json (anthropic-request request) anthropic-reply)))
(llm-register-format! 'google (lambda (request)
                                (post-json (google-request request) google-reply)))
