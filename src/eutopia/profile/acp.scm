;;; (eutopia profile acp) — the reusable assembly an ACP deployment starts from.
;;;
;;; assembly.md §Bundles and profiles are modules: a profile is an ordered list of bundle
;;; names. `base` and `core` are the harness; `acp-app` is what makes it reachable over ACP.
;;; A deployment adds its own identity and patched configuration, never another copy of these
;;; rows.

(define-module (eutopia profile acp)
  #:export (profile-bundles))

(define profile-bundles '(base core tools acp-app extensions))
