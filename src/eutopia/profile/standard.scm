;;; (eutopia profile standard) — the assembly a release ships.
;;;
;;; A profile is an ordered list of bundle names. Later bundles replace earlier rows by id,
;;; so the order is what a deployment that patches the profile inherits.

(define-module (eutopia profile standard)
  #:export (profile-bundles))

(define profile-bundles '(base core improvement tools long-task extensions))
