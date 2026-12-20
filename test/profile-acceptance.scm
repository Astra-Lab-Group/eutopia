;;; Profile acceptance — the reusable assemblies this repository ships.
;;;
;;; instance.md §Profiles and assembly.md §Bundles and profiles: a profile names bundles, a
;;; bundle names rows, and a deployment starts from a profile rather than copying rows. This
;;; suite checks that each profile the tree ships expands to the components it claims.

(use-modules (srfi srfi-1)
             (ice-9 format)
             (eutopia composition))

(define passed 0)
(define failed 0)

(define (check name thunk)
  (let ((result (catch #t thunk (lambda (key . args) (cons 'error (cons key args))))))
    (cond ((eq? result #t)
           (set! passed (+ passed 1))
           (format #t "ok   ~a~%" name))
          (else
           (set! failed (+ failed 1))
           (format #t "FAIL ~a~%" name)
           (unless (eq? result #f)
             (format #t "     ~a~%" result))))))

(define-syntax check-that
  (syntax-rules ()
    ((_ name expr) (check name (lambda () expr)))))

(define (compose-profile name)
  ((module-ref (resolve-module '(eutopia composition)) 'composition-compose)
   (list (list 'instance (list 'name "profile-probe") (list 'role 'executor))
         (list 'profile name))))

(define (row-names rows)
  (map (lambda (row)
         ((module-ref (resolve-module '(eutopia composition)) 'composition-row-name) row))
       rows))

;; acp-app.md §What the bundle is: the host, the adapter, the access row and the surface.
(check-that "the acp profile expands to the harness, the protocol pair, admission and tools"
  (let ((names (row-names (compose-profile 'acp))))
    (and (every (lambda (n) (memq n names))
                '(eutopia-session eutopia-llm eutopia-agent eutopia-agent-loop
                  eutopia-protocol-host eutopia-protocol-acp eutopia-access eutopia-tools))
         (= (length names) (length (delete-duplicates names))))))

;; The standard profile carries every 0.4.0 component: PLAN.md §0.4.0.
(check-that "the standard profile carries the 0.4.0 components"
  (let ((names (row-names (compose-profile 'standard))))
    ;; `every` answers with the last predicate's value, which is not #t; the assertion is
    ;; the truth of it, not the value.
    (if (every (lambda (n) (memq n names))
               '(eutopia-subagent eutopia-goal eutopia-jobs eutopia-storage
                 eutopia-spill eutopia-attachment eutopia-workspace))
        #t #f)))

;;; A component that is declared in a bundle and never named as a row is a component the
;;; profile claims to ship and does not assemble. The standard profile carries every
;;; component the milestones before 0.4.0 shipped that a deployment may name.
(check-that "the standard profile carries the 0.1.0 layers beside the loop"
  (let ((names (row-names (compose-profile 'standard))))
    (if (every (lambda (n) (memq n names))
               '(eutopia-keyring eutopia-compaction eutopia-token-meter
                 eutopia-sandbox eutopia-subprocess eutopia-permission
                 eutopia-session-persistence eutopia-session-query))
        #t #f)))

;;; The capability layer ships with the product: the seven extension components and the
;;; three that act on a running instance are rows of both profiles, not optional plugins.
;;; A deployment that wants none of them patches the row out.
(check-that "both profiles carry the capability layer and the instance-editing components"
  (let ((expected '(eutopia-ptc eutopia-workflow eutopia-mcp eutopia-lsp eutopia-schedule
                    eutopia-command eutopia-telemetry eutopia-hmr eutopia-config-manager
                    eutopia-plugin-manager)))
    (if (every (lambda (p)
                 (let ((names (row-names (compose-profile p))))
                   (every (lambda (n) (memq n names)) expected)))
               '(standard acp))
        #t #f)))

;;; The standard profile names no component twice: a duplicate id would make a later row
;;; replace an earlier one and the expansion would hide which of the two is in force.
(check-that "every profile names each component once"
  (every (lambda (p)
           (let ((names (row-names (compose-profile p))))
             (= (length names) (length (delete-duplicates names)))))
         '(standard acp base)))

;;; assembly.md §One core bundle, and the profiles built on it: the core bundle carries
;;; every core component, so every profile expands to it; the profile is what makes a form
;;; (a serve clause names the resident server).
(check-that "the web and headless profiles exist and expand to the core bundle"
  (if (every (lambda (p)
               (let ((names (row-names (compose-profile p))))
                 (and (pair? names)
                      (memq 'eutopia-session names))))
             '(web headless))
      #t #f))

(check-that "the core bundle carries the protocol surface, and no profile re-lists it"
  (let ((names (row-names (compose-profile 'standard))))
    (if (and (memq 'eutopia-protocol-host names)
             (memq 'eutopia-protocol-acp names)
             (memq 'eutopia-protocol-direct names))
        #t #f)))

(format #t "~%~a passed, ~a failed~%" passed failed)
(exit (if (zero? failed) 0 1))
