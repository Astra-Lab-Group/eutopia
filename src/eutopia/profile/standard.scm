;;; (eutopia profile standard) - the bare form: the core bundle and nothing else.
;;;
;;; assembly.md §One core bundle, and the profiles built on it: the core bundle carries every
;;; core component (including the protocol surface), so `standard` needs no `serve` clause;
;;; a deployment that wants no surface patches it out.

(define-module (eutopia profile standard)
  #:export (profile))

(define profile
  '((bundle eutopia)))
