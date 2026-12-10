;;; (eutopia profile base) — a reusable assembly.
;;;
;;; assembly.md §Bundles and profiles are modules: a profile is a module that exports an
;;; ordered list of bundle names. A profile names bundles; a bundle names rows.

(define-module (eutopia profile base)
  #:export (profile-bundles))

(define profile-bundles '(base))
