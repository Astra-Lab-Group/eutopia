;;; (eutopia bundle tools) — the tool surface a model calls.
;;;
;;; registry.md §Which tools this step admits: a tool row joins the registry the document's
;;; tools component holds. Each row injects `tools`, so the registry exists before the body
;;; registers into it. The surface a deployment exposes is this bundle; a deployment that
;;; wants fewer tools patches rows out of it rather than writing its own list.

(define-module (eutopia bundle tools)
  #:export (bundle-rows))

(define bundle-rows
  '((component (id tools)
               (name eutopia-tools)
               (version "0.1.1"))
    (component (id tool-fs)
               (name eutopia-tool-fs)
               (version "0.1.1")
               (inject tools))
    (component (id tool-search)
               (name eutopia-tool-search)
               (version "0.1.1")
               (inject tools))
    (component (id tool-terminal)
               (name eutopia-tool-terminal)
               (version "0.2.0")
               ;; The terminal runs a command inside a confined process: the sandbox resolves
               ;; the session's policy and establishes the confinement. The workspace
               ;; component supplies the session's bound root when it has one.
               (inject tools sandbox workspace)
               (config ((workspace "/tmp"))))
    (component (id tool-web)
               (name eutopia-tool-web)
               (version "0.1.1")
               (inject tools))
    (component (id tool-ask-user)
               (name eutopia-tool-ask-user)
               (version "0.1.0")
               (inject tools))
    (component (id tool-todo)
               (name eutopia-tool-todo)
               (version "0.1.1")
               (inject tools)
               ;; todo.md: whether several items may be in progress at once is declared when
               ;; the tool is composed, with no default. The standard profile runs one at a
               ;; time; a deployment that runs several patches this row.
               (config ((allowParallelInProgress . #f))))
    (component (id tool-credential)
               (name eutopia-tool-credential)
               (version "0.1.0")
               (inject tools))
    (component (id skill)
               (name eutopia-skill)
               (version "0.1.0")
               (inject tools))))
