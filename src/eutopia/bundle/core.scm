;;; (eutopia bundle core) — the harness's basic form: what 0.1.0 ships beyond the shared
;;; base, and every component the harness itself carries.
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
               (version "0.2.0")
               (inject agent llm session))
    ;; The root a session operates in: the sandbox asks it for the workspace root before it
    ;; resolves the constraints, so it belongs beside the layers that resolve.
    (component (id workspace)
               (name eutopia-workspace)
               (version "0.1.0"))
    ;; The record the loop writes and the layers that read it back: the store, the query
    ;; surface, and the two that keep the context inside the window.
    (component (id session-persistence)
               (name eutopia-session-persistence)
               (version "0.1.0"))
    (component (id session-query)
               (name eutopia-session-query)
               (version "0.1.0"))
    (component (id token-meter)
               (name eutopia-token-meter)
               (version "0.1.1"))
    (component (id compaction)
               (name eutopia-compaction)
               (version "0.1.1"))
    ;; What a process is started with, what constrains it, and whether an operation is
    ;; permitted before it starts: the three components behind every tool that runs one.
    (component (id subprocess)
               (name eutopia-subprocess)
               (version "0.1.0"))
    (component (id sandbox)
               (name eutopia-sandbox)
               (version "0.2.0"))
    (component (id permission)
               (name eutopia-permission)
               (version "0.1.0"))
    (component (id approval)
               (name eutopia-approval)
               (version "0.1.0"))
    ;; The harness's own credentials: `(eutopia program)` reaches this key when a provider
    ;; names a `keyring:` reference.
    (component (id keyring)
               (name eutopia-keyring)
               (version "0.1.0"))
    ;; The capability layer: what a complete agent has and the harness ships with it. These
    ;; are not optional plugins — what is optional is supplied by the ecosystem, published
    ;; by whoever wrote it, and never listed here.
    (component (id ptc)
               (name eutopia-ptc)
               (version "0.1.0"))
    (component (id workflow)
               (name eutopia-workflow)
               (version "0.1.0"))
    (component (id mcp)
               (name eutopia-mcp)
               (version "0.1.0"))
    (component (id lsp)
               (name eutopia-lsp)
               (version "0.1.0"))
    (component (id schedule)
               (name eutopia-schedule)
               (version "0.1.0"))
    (component (id command)
               (name eutopia-command)
               (version "0.1.0"))
    (component (id telemetry)
               (name eutopia-telemetry)
               (version "0.1.0"))
    ;; The three that act on a running instance: watching and reloading, editing a document
    ;; as data, and changing the component set while the instance runs.
    (component (id hmr)
               (name eutopia-hmr)
               (version "0.1.0"))
    (component (id config-manager)
               (name eutopia-config-manager)
               (version "0.1.0"))
    (component (id plugin-manager)
               (name eutopia-plugin-manager)
               (version "0.1.0"))))
