;;; (eutopia bundle acp-app) — the rows that make a deployment reachable over ACP.
;;;
;;; Written from the protocol repository's acp-app.md §What the bundle is: the protocol host
;;; (a session has an address), the ACP adapter (the address speaks ACP), the direct wire
;;; (the address speaks the harness's own protocol), the access row (a connection is a
;;; question with an answer), and the tool surface a prompt lands on.

(define-module (eutopia bundle acp-app)
  #:export (bundle-rows))

(define bundle-rows
  '((component (id protocol-host)
               (name eutopia-protocol-host)
               (version "0.4.0"))
    (component (id protocol-acp)
               (name eutopia-protocol-acp)
               (version "0.6.0")
               (inject protocol-host))
    (component (id protocol-direct)
               (name eutopia-protocol-direct)
               (version "0.1.0")
               (inject protocol-host))
    (component (id access)
               (name eutopia-access)
               (version "0.1.0"))
    (component (id tools)
               (name eutopia-tools)
               (version "0.1.1"))))
