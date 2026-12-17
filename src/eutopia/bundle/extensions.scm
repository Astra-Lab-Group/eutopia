;;; (eutopia bundle extensions) — the capability layer and the components that change a
;;; running harness.
;;;
;;; A bundle ships with the product: these are not optional plugins. What is genuinely
;;; optional is supplied by the ecosystem — a memory store, a credential backend — and is
;;; published by whoever wrote it, never listed here.
;;;
;;; `eutopia-hmr`, `eutopia-config-editor` and `eutopia-plugin-manager` are the three that
;;; act on the running instance. They take no service from another row: each is reached by
;;; whoever edits a document or a component set, so no `inject` names anything.

(define-module (eutopia bundle extensions)
  #:export (bundle-rows))

(define bundle-rows
  '((component (id ptc)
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
    (component (id hmr)
               (name eutopia-hmr)
               (version "0.1.0"))
    (component (id config-editor)
               (name eutopia-config-editor)
               (version "0.1.0"))
    (component (id plugin-manager)
               (name eutopia-plugin-manager)
               (version "0.1.0"))))
