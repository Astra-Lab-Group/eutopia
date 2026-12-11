(add-to-load-path "src")
(add-to-load-path "../eutopia-cordis/src")
(use-modules (ice-9 format) (eutopia program))

(define run (boot (cadr (command-line))))
(format #t "answer: ~s~%" (run "Reply with exactly: pong"))
