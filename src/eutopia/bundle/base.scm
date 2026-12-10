;;; (eutopia bundle base) — the shared core every deployment starts from.
;;;
;;; assembly.md §Bundles and profiles are modules: a bundle is a module that exports its
;;; rows. A later bundle's row with an id already present replaces this one.

(define-module (eutopia bundle base)
  #:export (bundle-rows))

(define bundle-rows
  '((component (id session)
               (name eutopia-session)
               (version "0.1.0"))
    (component (id session-projection)
               (name eutopia-session-projection)
               (version "0.1.0")
               (inject session))
    (component (id llm)
               (name eutopia-llm)
               (version "0.1.0"))
    (component (id agent)
               (name eutopia-agent)
               (version "0.1.0")
               (inject llm session))))
