;; Everything a contributor needs, and everything CI needs. No network at build time.
;;
;;   guix shell -D -f guix.scm -- make check

(use-modules (gnu packages python)
             (guix build-system trivial)
             (guix gexp)
             (guix packages))

(package
  (name "eutopia-dev")
  (version "0")
  (source #f)
  (build-system trivial-build-system)
  (arguments
   (list #:builder #~(mkdir-p (string-append #$output "/share"))))
  (inputs (list python))
  (synopsis "Development environment for the harness documents")
  (description
   "The Python interpreter the document checks use. This repository is documents; it has
no code to compile, and a larger environment would be a sign that something that is not a
document has moved in.")
  (home-page "https://example.invalid")
  (license #f))
