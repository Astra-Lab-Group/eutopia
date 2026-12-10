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
  #:use-module (ice-9 format)
  #:use-module (eutopia llm)
  #:use-module (web client)
  #:use-module (web response)
  #:use-module (web uri)
  #:use-module (ice-9 rdelim)
  #:use-module (json)
  #:export (chat-completion-request
            chat-completion-reply
            chat-completion-status
            chat-completion-format))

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

(define (field alist key)
  (let ((p (and (list? alist) (assq key (filter pair? alist)))))
    (and p (cdr p))))

;; model.md §Providers: `chat-completion` fixes the path `/chat/completions`, sends messages
;; with roles, and carries the credential in an `Authorization` header. Which path to send to is
;; part of what the format fixes, so the entry's endpoint travels here rather than being
;; assembled by the caller.
(define (chat-completion-request request)
  (let* ((endpoint (field request 'endpoint))
         (model (field request 'model))
         (credential (field request 'credential))
         (messages (or (field request 'messages) '()))
         (tools (or (field request 'tools) '())))
    (list (cons 'uri (string-append endpoint "/chat/completions"))
          (cons 'method 'POST)
          (cons 'headers (list (cons 'Content-Type "application/json")
                               (cons 'Authorization
                                     (string-append "Bearer " (or credential "")))))
          (cons 'body (list (cons 'model model)
                            (cons 'messages (map message->wire messages))
                            (if (null? tools)
                                (cons 'tools #f)
                                (cons 'tools (map tool->wire tools))))))))

(define (message->wire message)
  (let ((role (message-role message))
        (content (message-content message)))
    ;; The wire carries text as a string and a tool call as an entry of its own; the block
    ;; vocabulary is what this module is here to translate.
    (if (any (lambda (b) (and (block? b) (block-tool-call b))) content)
        (list (cons 'role (symbol->string role))
              (cons 'content #f)
              (cons 'tool_calls
                    (map (lambda (b)
                           (let ((call (block-tool-call b)))
                             (list (cons 'id (field call 'id))
                                   (cons 'type "function")
                                   (cons 'function
                                         (list (cons 'name (field call 'name))
                                               (cons 'arguments
                                                     (scm->json-string
                                                      (field call 'arguments))))))))
                         (filter (lambda (b) (and (block? b) (block-tool-call b))) content))))
        (list (cons 'role (symbol->string role))
              (cons 'content (apply string-append
                                    (filter-map block-text content)))))))

(define (tool->wire tool)
  (list (cons 'type "function")
        (cons 'function
              (list (cons 'name (symbol->string (car tool)))
                    (cons 'description (field (cdr tool) 'description))
                    (cons 'parameters (field (cdr tool) 'parameters))))))

;; ---------------------------------------------------------------------------
;; The reply
;; ---------------------------------------------------------------------------

;; model.md: "A message is a sequence of content blocks. A provider maps its wire format onto
;; these; nothing else in the harness sees a provider's shape."
(define (chat-completion-reply wire)
  (let* ((choices (field wire 'choices))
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
                 (or calls '())))))))

;; ---------------------------------------------------------------------------
;; The format, and the HTTP call around it
;; ---------------------------------------------------------------------------

(define (chat-completion-format request)
  ;; The whole exchange happens here so the loop sees one reply or one failure, exactly as it
  ;; does for a format that answers from memory.
  (let* ((prepared (chat-completion-request request))
         (uri (field prepared 'uri))
         (body (field prepared 'body)))
    (catch #t
      (lambda ()
        (let ((response (http-request uri
                                      #:method 'POST
                                      #:headers (field prepared 'headers)
                                      #:body (json-string->scm body)
                                      #:streaming? #f)))
          (cond
           ((not (= 200 (response-code response)))
            (make-failure (chat-completion-status (response-code response))
                          (format #f "the endpoint answered ~a" (response-code response))))
           (else
            (chat-completion-reply (json->scm (read-string (response-body-port response))))))))
      (lambda (key . args)
        (make-failure 'transport (format #f "~a: ~a" key args))))))

;; Registering is what loading this module does, so a deployment that uses a scripted format
;; pays neither the JSON reader nor the HTTP client.
(llm-register-format! 'chat-completion chat-completion-format)
