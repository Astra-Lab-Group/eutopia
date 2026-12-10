;; Y1 — the chat-completion format against a real endpoint.
;;
;; Not part of the gate: it needs a key and a network, so it runs when a person runs it.
;; The key comes from the environment and appears in no file and no output.
;;
;;   HERMES_CUSTOM_AIGATE_API_KEY=... make y1
;;
;; Or directly:
;;   guix shell -D -f guix.scm -- guile -L src -L ../eutopia-cordis/src test/y1.scm

(use-modules (srfi srfi-1)
             (ice-9 format))

(add-to-load-path "src")
(add-to-load-path "../eutopia-cordis/src")

(use-modules (eutopia llm)
             (eutopia llm formats))

(define endpoint
  ;; config.yaml says http://homecentre01.nb.internal:20128/v1. The name resolves to IPv6 and
  ;; an IPv4 attempt does not arrive, so the run names the address the host actually answers on.
  (or (getenv "Y1_ENDPOINT")
      "http://[fd5b:7897:1707:8f5:7bae:9bc9:17bc:94a5]:20128/v1"))

(define model (or (getenv "Y1_MODEL") "main"))

(define (main)
  (let ((key (getenv "HERMES_CUSTOM_AIGATE_API_KEY")))
    (unless key
      (format (current-error-port) "Y1: no credential in the environment~%")
      (exit 2))
    (format #t "endpoint: ~a~%model:    ~a~%key:      ~a***~%~%"
            endpoint model (substring key 0 3))
    ;; The provider is built from an entry, exactly as a document would build one.
    (let ((provider (llm-build-provider
                     (list (list 'format 'chat-completion)
                           (list 'endpoint endpoint)
                           (list 'model model)
                           (list 'credential key)
                           (list 'window 128000)))))
      (llm-configure! provider (list 'window 128000))
      (let* ((conversation (list (llm-message
                                  (list 'role 'user)
                                  (list 'content (list (text-block
                                                        "Reply with exactly the word: pong"))))))
             (reply (apply llm-call (list (list 'messages conversation)))))
        (cond
         ((failure? reply)
          (format #t "FAIL: ~a — ~a~%"
                  (failure-kind-of reply) (failure-message-of reply))
          (exit 1))
         (else
          (let ((text (apply string-append
                             (filter-map block-text (message-content reply)))))
            (format #t "ok  replied: ~s~%" text)
            (exit 0))))))))

(main)
