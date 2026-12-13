;;; (eutopia bundle core) — what 0.1.0 ships beyond the shared base.
;;;
;;; assembly.md §Bundles and profiles are modules: a bundle exports its rows, and a row with
;;; an id the base already carries replaces it. This bundle adds the loop and the assembler
;;; that 0.1.0 runs; the components behind `eutopia-tools`, `eutopia-execution`,
;;; `eutopia-security` and `eutopia-context` are rows of their own deployments, because each
;;; replaces one of these rather than all of them.

(define-module (eutopia bundle core)
  #:export (bundle-rows))

(define bundle-rows
  '((component (id system-prompt)
               (name eutopia-system-prompt)
               (version "0.1.0"))
    (component (id agent-instructions)
               (name eutopia-agent-instructions)
               (version "0.1.0"))
    (component (id agent-loop)
               (name eutopia-agent-loop)
               (version "0.1.0")
               (inject agent llm session))))
