;;; eutopia-distribution — where this tree says the modules of its components are.
;;;
;;; assembly.md §Resolution: resolution asks a provider, and a provider is a distribution
;;; concern. An installed package answers from the evidence its build recorded; a development
;;; tree answers from this module.
;;;
;;; A component's name describes what it does; a module's name describes where its code
;;; lives. The two need not agree — `eutopia-sandbox` is provided by `(eutopia confinement)`,
;;; and `eutopia-tool-fs` by `(eutopia tool-files)` — so the tree states the mapping rather
;;; than leaving the resolver to derive one from the other. Only the pairs the naming rule
;;; cannot reach are here: a component whose module follows the rule needs no entry, because
;;; stating it twice would make two places able to disagree.

(define-module (eutopia distribution)
  #:export (component-modules))

(define component-modules
  '((eutopia-sandbox . (eutopia confinement))
    (eutopia-tool-fs . (eutopia tool-files))
    ;; The interface server's module is named for what it does rather than for the component:
    ;; `eutopia-ui-server` is provided by `(eutopia web)`.
    (eutopia-ui-server . (eutopia web))))
