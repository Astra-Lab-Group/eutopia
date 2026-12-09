;;; eutopia-llm — the provider-neutral call.
;;;
;;; Written from docs/reference/model.md. The layer speaks one vocabulary of messages and
;;; content blocks, streams events, reports a closed set of failures, and does not know that
;;; tools exist: it returns a tool call as a block, and interpreting it belongs to the loop.

(define-module (eutopia llm)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-9)
  #:use-module (ice-9 format)
  #:export (llm-call llm-configure!
            text-block tool-call-block tool-result-block
            llm-message
            block-text block-tool-call block?
            message-role message-content
            failure? failure-kind-of failure-message-of
            closed-failure-kinds make-failure
            llm-usage
            ;; the keyword forms the contract is written in
            messages tools window on-event role content id name arguments))

(define-syntax messages
  (syntax-rules () ((_ value) (list 'messages value))))
(define-syntax tools
  (syntax-rules () ((_ value) (list 'tools value))))
(define-syntax window
  (syntax-rules () ((_ value) (list 'window value))))
(define-syntax on-event
  (syntax-rules () ((_ value) (list 'on-event value))))
(define-syntax role
  (syntax-rules () ((_ value) (list 'role value))))
(define-syntax content
  (syntax-rules () ((_ value) (list 'content value))))
(define-syntax id
  (syntax-rules () ((_ value) (list 'id value))))
(define-syntax name
  (syntax-rules () ((_ value) (list 'name value))))
(define-syntax arguments
  (syntax-rules () ((_ value) (list 'arguments value))))

(define (field fields key)
  "The value of KEY in the keyword fields, or #f. A caller may pass a plain value where a
   field list is expected, and the list may hold values that are not keyword pairs; only the
   matching keyword is read."
  (and (list? fields)
       (let ((p (assq key (filter pair? fields))))
         (and p (cadr p)))))

(define (llm-configure! provider)
  "Set the provider these calls use. A provider is a value the deployment holds, not a
   component: model.md's interface has no `config` argument, so the layer must be told once
   rather than on every call."
  (set! *provider* provider)
  (list 'configured))

;; ---------------------------------------------------------------------------
;; Content blocks
;; ---------------------------------------------------------------------------

;; model.md §One vocabulary: "A message is a sequence of content blocks." A provider maps its
;; wire format onto these; nothing else in the harness sees a provider's shape.
(define-record-type <block>
  (make-block kind payload)
  block?
  (kind    block-kind)
  (payload block-payload))

(define (text-block value)
  "A block carrying text. The provider-neutral name for what a model said."
  (make-block 'text value))

(define (tool-call-block . fields)
  "A block carrying a tool call. The model layer produces it and does not act on it."
  (make-block 'tool-call
              (list (cons 'id (field fields 'id))
                    (cons 'name (field fields 'name))
                    (cons 'arguments (field fields 'arguments)))))

(define (tool-result-block . fields)
  (make-block 'tool-result (list (cons 'id (field fields 'id))
                                 (cons 'content (field fields 'content)))))

(define (message-role m)
  "The role a message carries, or #f if M is not a message."
  (and (block? m) (eq? (block-kind m) 'message)
       (let ((p (assq 'role (block-payload m)))) (and p (cdr p)))))

(define (message-content m)
  "The content blocks a message carries, or #f if M is not a message.

   A message is a block whose payload holds a role and a block list. Reading it here keeps
   the shape of a message private to this layer: a loop asks for the blocks, not for the
   association list that happens to hold them."
  (and (block? m) (eq? (block-kind m) 'message)
       (let ((p (assq 'content (block-payload m)))) (and p (cdr p)))))

(define (block-text b)
  (and (block? b) (eq? (block-kind b) 'text) (block-payload b)))

(define (block-tool-call b)
  "The call a block carries, or #f. A loop reads this; the model layer never dispatches it."
  (and (block? b) (eq? (block-kind b) 'tool-call) (block-payload b)))

(define (llm-message . fields)
  (make-block 'message (list (cons 'role (field fields 'role))
                             (cons 'content (field fields 'content)))))

;; ---------------------------------------------------------------------------
;; Failures: a closed set
;; ---------------------------------------------------------------------------

;; model.md: "An error is one of a closed set — refused, rate-limited, context-too-long,
;; transport failure — never a provider's prose passed through."
(define closed-failures '(refused rate-limited context-too-long transport))

(define (closed-failure-kinds)
  "The set a failure can be drawn from. model.md makes it closed so a caller can branch on it."
  closed-failures)

(define-record-type <failure>
  (make-failure kind detail)
  failure?
  (kind   failure-kind)
  (detail failure-message))

(define (failure-kind-of f) (failure-kind f))
(define (failure-message-of f) (failure-message f))

(define (llm-usage . fields)
  (list (cons 'prompt (field fields 'prompt))
        (cons 'completion (field fields 'completion))))

;; ---------------------------------------------------------------------------
;; The call
;; ---------------------------------------------------------------------------

(define *provider* #f)

(define (select-provider config)
  "The provider to use. A provider is a value of the deployment rather than a component: this
   layer holds it and adapts nothing itself. A call may name one; otherwise the configured
   one is used, which is what lets the layer's interface stay as model.md describes it."
  (or (let ((p (and (list? config) (assq 'provider (filter pair? config)))))
        (and p (procedure? (cadr p)) (cadr p)))
      *provider*))

(define (llm-call . fields)
  "Call the model. Emits events through `on-event` as they arrive, and returns the final
   message or a failure from the closed set."
  (let* ((provider (select-provider (or (field fields 'config) '())))
         (msgs (or (field fields 'messages) '()))
         (tools-supplied (or (field fields 'tools) '()))
         (window-supplied (or (field fields 'window) 200000))
         (emit (or (field fields 'on-event) (lambda (event) #t))))
    (if (not provider)
        (make-failure 'transport "no provider is configured")
        (catch #t
          (lambda ()
            (let ((request (list (cons 'messages msgs)
                                 (cons 'tools tools-supplied)
                                 (cons 'window window-supplied)
                                 (cons 'on-event emit))))
              (let ((reply (provider request)))
                (emit (list (cons 'event 'done)))
                reply)))
          (lambda (key . args)
            (make-failure (if (memq key closed-failures) key 'transport)
                          (format #f "~a: ~a" key args)))))))
