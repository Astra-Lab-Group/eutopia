;;; (eutopia profile base) - a reusable minimal assembly: the four rows a deployment needs
;;; before any capability is stacked on top.
;;;
;;; It names no bundle, so it is the smallest unit that composes: the session, its
;;; projection, the model layer and the agent. Stacks are built by other profiles or a
;;; deployment's own `(components ...)`.

(define-module (eutopia profile base)
  #:export (profile))

(define profile
  '((component (id session)
               (name eutopia-session)
               (version "0.2.0"))
    (component (id session-projection)
               (name eutopia-session-projection)
               (version "0.2.0")
               (inject session))
    (component (id llm)
               (name eutopia-llm)
               (version "0.3.1"))
    (component (id agent)
               (name eutopia-agent)
               (version "0.1.0")
               (inject llm session))))
