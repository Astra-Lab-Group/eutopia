;;; The core repository's components, as assertions.
;;;
;;; Every assertion below is written from a clause of one of the documents in docs/reference/:
;;; assembly.md (loader, plugin-manager, hmr, config-manager), agent.md (agent, agent-loop,
;;; system-prompt, agent-instructions), model.md (llm), session.md (session,
;;; session-persistence, session-projection, session-query), tools.md (tools).
;;;
;;; Where an assertion and a document disagree, the document is right and the assertion is the
;;; bug. The suite is written before the implementation exists: it states what a passing
;;; implementation must do, so "not implemented yet" is a visible failure.

(use-modules (srfi srfi-1)
             (eutopia service)
             (eutopia home)
             (ice-9 format)
             (ice-9 rdelim)
             (ice-9 receive))

(define passed 0)
(define failed 0)
(define reported '())

(define (module-export-list name)
  "The names the module called NAME exports, and that it defines.

   `module-for-each' walks the interface, which lists a name the module declares in its
   export list whether or not anything is bound to it: a module exporting a name it never
   defines still satisfies a membership test against this list. Binding is what the check
   is about, so an unbound name is not an export here."
  (let ((iface (resolve-interface name))
        (out '()))
    (module-for-each (lambda (sym var)
                       (when (variable-bound? var)
                         (set! out (cons sym out))))
                     iface)
    out))

(define (exports? module name)
  "Whether a consumer importing MODULE can reach NAME.

   Looking the name up in the module's own bindings finds private definitions too, so an
   operation moved behind a component's key would still answer yes. The interface is what
   an export list decides, and a name declared there but never defined is not reachable —
   its variable is present and unbound."
  (catch #t
    (lambda ()
      (let* ((iface (resolve-interface module))
             (v (module-variable iface name)))
        (and v (variable-bound? v) #t)))
    (lambda (key . args) #f)))


(define (need component module names)
  "Fail once per component, naming every export it is missing."
  (let ((missing (filter (lambda (n) (not (exports? module n))) names)))
    (if (null? missing)
        #t
        (begin
          (unless (memq component reported)
            (set! reported (cons component reported))
            (format #t "FAIL ~a is missing ~a~%" component
                    (string-join (map symbol->string missing) ", "))
            (set! failed (+ failed 1)))
          #f))))

;;; The keyword forms the contracts are written in.
(define-syntax check-that
  (syntax-rules ()
    ((_ description expr)
     (let ((result (catch #t
                     (lambda () expr)
                     (lambda (key . args) (cons 'raised (cons key args))))))
       (if (eq? result #t)
           (begin (format #t "ok   ~a~%" description) (set! passed (+ passed 1)))
           (begin (format #t "FAIL ~a~%     got: ~s~%" description result)
                  (set! failed (+ failed 1))))))))
(define-syntax path
  (syntax-rules () ((_ value) (list 'path value))))
(define-syntax field
  (syntax-rules () ((_ value) (list 'field value))))
(define-syntax volatile?
  (syntax-rules () ((_ value) (list 'volatile? value))))
(define-syntax id
  (syntax-rules () ((_ value) (list 'id value))))
(define-syntax producer
  (syntax-rules () ((_ value) (list 'producer value))))
(define-syntax entry
  (syntax-rules () ((_ rest ...) (list 'entry rest ...))))
(define-syntax kind
  (syntax-rules () ((_ value) (list 'kind value))))
(define-syntax content
  (syntax-rules () ((_ value) (list 'content value))))
(define-syntax window
  (syntax-rules () ((_ value) (list 'window value))))
(define-syntax task
  (syntax-rules () ((_ value) (list 'task value))))
(define-syntax name
  (syntax-rules () ((_ value) (list 'name value))))
(define-syntax schema
  (syntax-rules () ((_ value) (list 'schema value))))
(define-syntax execute
  (syntax-rules () ((_ value) (list 'execute value))))
(define-syntax arguments
  (syntax-rules () ((_ value) (list 'arguments value))))
(define-syntax agent
  (syntax-rules () ((_ rest ...) (list 'agent rest ...))))
(define-syntax role
  (syntax-rules () ((_ value) (list 'role value))))
(define-syntax session
  (syntax-rules () ((_ value) (list 'session value))))

;;; ===========================================================================
;;; assembly.md — a document becomes running components
;;; ===========================================================================

(define (assembly-ready?)
  (need "eutopia-loader" '(eutopia loader) '(loader-read loader-resolve loader-graph)))

;; assembly.md: "The loader stops at the graph. It does not decide activation order."
(check-that "the loader yields entries and a graph, and nothing runnable"
  (if (assembly-ready?)
      (and (not (exports? '(eutopia loader) 'loader-activate))
           (not (exports? '(eutopia loader) 'loader-load))
           (not (exports? '(eutopia loader) 'loader-start)))
      #f))

;; assembly.md: "The whole graph is checked before any component activates. A missing provider
;; is a construction failure, not a partial start."
(check-that "a declared dependency with no provider is a construction failure"
  (if (assembly-ready?)
      (let* ((read-doc (module-ref (resolve-module '(eutopia loader)) 'loader-read))
             (resolve (module-ref (resolve-module '(eutopia loader)) 'loader-resolve))
             ;; The fixture is written here rather than left in /tmp: a document that
             ;; declares a dependency nothing provides. Depending on a file nobody creates
             ;; made this assertion pass or fail with the weather.
             (_fixture (with-output-to-file "/tmp/eutopia-missing-provider.scm"
                         (lambda ()
                           (write '(ipsitas (name probe) (role executor)
                                     (components
                                      (component (id llm)
                                                (name eutopia-llm)
                                                (version "0.1.0")
                                                (inject ghost))))))))
             (doc (read-doc (path "/tmp/eutopia-missing-provider.scm")))
             (outcome (catch #t
                        (lambda () (resolve doc))
                        (lambda (key . args) (cons key args)))))
        ;; The document must load — otherwise a read error would pass this assertion and
        ;; prove nothing about resolution. Resolution must then fail, and fail by naming the
        ;; dependency rather than by a later accident.
        (and (pair? doc)
             (pair? outcome)
             (eq? (car outcome) 'loader-missing-provider)))
      #f))


;; assembly.md: "A configuration field that the component declares as `volatile` is written
;; back without a restart; any other configuration field restarts the component's fiber; a
;; structural change rebuilds the entry. Three levels, not two."
(check-that "a change is classified into one of three levels"
  (if (need "eutopia-plugin-manager" '(eutopia plugin-manager) '(change-classify))
      (let ((classify (module-ref (resolve-module '(eutopia plugin-manager)) 'change-classify)))
        (and (eq? (classify (field 'config) (volatile? #t)) 'write-back)
             (eq? (classify (field 'config) (volatile? #f)) 'restart)
             (eq? (classify (field 'name) (volatile? #f)) 'rebuild)))
      #f))


;; assembly.md: "config-manager reads and writes the document; it applies nothing." and "A write
;; is atomic and whole."
(check-that "the document editor round-trips and applies nothing"
  (if (need "eutopia-config-manager" '(eutopia config-manager)
           '(config-manager-read config-manager-write config-manager-set))
      (let* ((ed (resolve-module '(eutopia config-manager)))
             (read* (module-ref ed 'config-manager-read))
             (write* (module-ref ed 'config-manager-write))
             (set* (module-ref ed 'config-manager-set))
             (p "/tmp/eutopia-invariants-instance.scm")
             (doc '(ipsitas (name "t") (role executor)
                            (components (component (id llm) (name eutopia-llm)))))
             (changed (set* doc (list 'key 'policy) (list 'value '((x 1))))))
        (when (file-exists? p) (delete-file p))
        (write* changed (list 'path p))
        (let ((back (read* (list 'path p))))
          ;; Setting a field adds it and leaves the rest; the file is the whole document.
          (and (equal? back changed)
               (equal? back (read* (list 'path p)))
               ;; The editor applies nothing: no export that activates, loads or starts.
               (not (exports? '(eutopia config-manager) 'config-manager-apply))
               (not (exports? '(eutopia config-manager) 'config-manager-reload)))))
      #f))

;; assembly.md: "It is the one place runtime configuration is read or written ... a reader
;; that needs the document as it stands asks the manager, and nobody opens the document
;; itself." The service answers the document the deployment runs with when the caller names
;; no path: the program puts `eutopia-document-path` on the context and the manager reads it.
(check-that "the service reads the document the context names when no path is given"
  (if (need "eutopia-config-manager" '(eutopia config-manager)
           '(config-manager-service config-manager-read config-manager-write))
      (let* ((ed (resolve-module '(eutopia config-manager)))
             (cordis (resolve-module '(eutopia cordis)))
             (root-context (module-ref cordis 'root-context))
             (ctx-provide (module-ref cordis 'ctx-provide))
             (service (module-ref ed 'config-manager-service))
             (write* (module-ref ed 'config-manager-write))
             (p "/tmp/eutopia-invariants-doc-path.scm")
             (doc '(ipsitas (name "t") (role executor)
                            (components (component (id llm) (name eutopia-llm)))))
             (ctx (root-context)))
        (when (file-exists? p) (delete-file p))
        ;; the program's role: the path goes on the context, then the component activates
        (write* doc (list 'path p))
        (ctx-provide ctx 'eutopia-document-path p)
        (let* ((svc (service ctx))
               (back ((service-ref svc 'read))))
          ;; a read naming no path answers the deployment's document
          (and (equal? back doc)
               ;; a write naming no path lands on the same document
               (begin ((service-ref svc 'write) doc)
                      (equal? ((service-ref svc 'read)) doc)))))
      #f))

;; assembly.md: "HMR watches, and reloads; it does not decide what the new entries are. Two
;; changes in quick succession are serialised, not interleaved."
(check-that "two reloads do not interleave"
  (if (need "eutopia-hmr" '(eutopia hmr) '(hmr-watch hmr-reload hmr-detect))
      (let* ((h (resolve-module '(eutopia hmr)))
             (watch (module-ref h 'hmr-watch))
             (reload (module-ref h 'hmr-reload))
             (detect (module-ref h 'hmr-detect))
             (log '()))
        (watch (list 'paths (list "/tmp/watched")) (list 'on-change (lambda (p) p)))
        ;; A change under a watched path is reported; one outside it is not.
        (let ((seen (detect (list 'changed (list "/tmp/watched/a.scm" "/elsewhere/b.scm")))))
          (and (equal? seen '("/tmp/watched/a.scm"))
               ;; A reload that starts another reload queues it rather than interleaving.
               (let ((outer (reload (list 'on-change
                                          (lambda ()
                                            (set! log (cons 'outer log))
                                            (reload (list 'on-change
                                                          (lambda () (set! log (cons 'inner log))))))))))
                 (and (equal? '(outer inner) (reverse log)))))))
      #f))


;;; ===========================================================================
;;; session.md — the record, and what is derived from it
;;; ===========================================================================

(define (session-ready?)
  (need "eutopia-session" '(eutopia session)
        '(session-open session-append session-entries session-entry is-entry?)))

;; session.md: "An entry is never modified once written. Compaction does not delete entries."
(check-that "the record has no operation that modifies or removes an entry"
  (if (session-ready?)
      (and (not (exports? '(eutopia session) 'session-delete))
           (not (exports? '(eutopia session) 'session-replace))
           (not (exports? '(eutopia session) 'session-edit)))
      #f))

;; session.md: "Each entry carries an identifier, a time, a kind and its content."
(check-that "an appended entry carries an identifier, a time, a kind and its content"
  (if (session-ready?)
      (let* ((mod (resolve-module '(eutopia session)))
             (open* (module-ref mod 'session-open))
             (append* (module-ref mod 'session-append))
             (entries (module-ref mod 'session-entries))
             (build (module-ref mod 'session-entry))
             (is-entry? (module-ref mod 'is-entry?))
             (e-id (module-ref mod 'entry-id-of))
             (e-time (module-ref mod 'entry-time-of))
             (e-kind (module-ref mod 'entry-kind-of))
             (e-content (module-ref mod 'entry-content-of))
             (record (open* (id "task-1") (producer 'user)))
             (e (append* record (build (kind 'task) (content "do the thing") (producer 'user)))))
        (and (is-entry? e)
             (string? (e-id e))
             (number? (e-time e))
             (eq? (e-kind e) 'task)
             (equal? (e-content e) "do the thing")
             (= 1 (length (entries record)))))
      #f))

;; protocol.md §Trajectory: "the record's own entries — the ledger, not the projection. Every
;; entry is answered, including the ones the projection passes over (usage, todo, plugin:)".
;; A component records the state it owns under its own namespace (`plugin:subagents/live`,
;; `plugin:goals/status`), and the projection drops those entries so the conversation grows no
;; bubble for them. That makes the ledger the only road a surface has to those states, so both
;; halves are asserted: the record keeps them, and the projection passes them over.
(check-that "the record keeps a component's own entries, and the projection passes them over"
  (if (session-ready?)
      (let* ((mod (resolve-module '(eutopia session)))
             (open* (module-ref mod 'session-open))
             (append* (module-ref mod 'session-append))
             (entries (module-ref mod 'session-entries))
             (build (module-ref mod 'session-entry))
             (kind-of (module-ref mod 'entry-kind-of))
             (content-of (module-ref mod 'entry-content-of))
             (hp (resolve-module '(eutopia history-projection)))
             (->update (module-ref hp 'entry->update))
             (record (open* (list 'role 'executor)))
             (field-of (lambda (content key)
                         (let ((p (and (list? content) (assq key content))))
                           (and p (cadr p))))))
        (append* record (build (list 'kind 'plugin:subagents/live)
                              (list 'content (list (list 'subagent "child-1")
                                                   (list 'provider "executor")))
                              (list 'producer 'agent)))
        (append* record (build (list 'kind 'plugin:goals/status)
                              (list 'content (list (list 'goal "g1")
                                                   (list 'status "running")))
                              (list 'producer 'agent)))
        (let* ((kept (entries record))
               (plugin (filter (lambda (e) (eq? (kind-of e) 'plugin:goals/status)) kept)))
          (and (= 2 (length kept))
               ;; the entries survive as the component wrote them
               (equal? "child-1" (field-of (content-of (car kept)) 'subagent))
               (equal? "executor" (field-of (content-of (car kept)) 'provider))
               ;; and the projection is what passes them over
               (not (->update 0 (car kept)))
               (not (->update 1 (car plugin)))
               ;; an ordinary entry is still projected: the skip is the namespace, not a blanket
               (pair? (->update 0 (append* record (build (list 'kind 'task)
                                                        (list 'content "do the thing")
                                                        (list 'producer 'user))))))))
      #f))

;; session.md §Storage and §Recovery: a record is one document per task, and an incomplete
;; last entry is discarded rather than failing the session.
(check-that "a record round-trips through its document, and a torn tail is discarded"
  (if (need "eutopia-session-persistence" '(eutopia session-persistence)
           '(session-store session-load))
      (let* ((sp (resolve-module '(eutopia session-persistence)))
             (store (module-ref sp 'session-store))
             (load* (module-ref sp 'session-load))
             (sm (resolve-module '(eutopia session)))
             (open* (module-ref sm 'session-open))
             (append* (module-ref sm 'session-append))
             (build (module-ref sm 'session-entry))
             (entries (module-ref sm 'session-entries))
             (e-id (module-ref sm 'entry-id-of))
             (e-time (module-ref sm 'entry-time-of))
             (p "/tmp/eutopia-invariants-session.scm"))
        (when (file-exists? p) (delete-file p))
        (let ((r (open* (id "t-rt") (producer 'user))))
          (append* r (build (kind 'task) (content "first") (producer 'user)))
          (append* r (build (kind 'reply) (content "second") (producer 'model)))
          (store r (path p))
          (let ((back (load* (path p))))
            ;; Torn tail: the file ends mid-entry, as a partial write would leave it.
            (call-with-output-file p (lambda (out)
                                       (display "(record (schema 1) (task \"t-torn\") (entries " out)
                                       (display "(entry (id \"e1\") (kind task)))" out)
                                       (display "(entry (id \"e2\") (kind repl" out)))
            (let ((torn (catch #t (lambda () (load* (path p))) (lambda (k . a) 'failed))))
              (and (= 2 (length (entries back)))
                   ;; A stored entry reads back as itself: the identifier that a later
                   ;; `since` cursor or a fork's `at` names survives the round trip, and
                   ;; so does its time.
                   (equal? (map e-id (entries back)) (map e-id (entries r)))
                   (equal? (map e-time (entries back)) (map e-time (entries r)))
                   ;; An unreadable document is an error, never an empty session.
                   (eq? torn 'failed))))))
      #f))

;; session.md §Entries a component owns: a component whose state belongs to it records under
;; its own namespace rather than extending the session's vocabulary, and a name that does not
;; follow the grammar is refused at write time rather than accepted as a kind the projection
;; would then have to guess at.
(check-that "an entry under plugin: is refused when its name does not follow the grammar"
  (if (session-ready?)
      (let* ((mod (resolve-module '(eutopia session)))
             (build (module-ref mod 'session-entry))
             (e-kind (module-ref mod 'entry-kind-of))
             ;; The fields are built as plain lists rather than through the `kind` keyword
             ;; form: that form takes its argument as a literal, so a variable passed to it
             ;; would be read as a name rather than as the value to store.
             (refused? (lambda (name)
                         (catch #t
                           (lambda () (build (list 'kind name) (list 'content "x")) #f)
                           (lambda (key . args) #t)))))
        (and (refused? 'plugin:Jobs)
             (refused? 'plugin:jobs/)
             (refused? 'plugin:/jobs)
             ;; A name outside the namespace is not this rule's business: it is an unknown
             ;; kind, which the projection passes over rather than a malformed plugin name.
             (equal? (e-kind (build (list 'kind 'jobs) (list 'content "x"))) 'jobs)))
      #f))

;; The namespace is closed but open to its owner: a well-formed name is accepted, and the
;; record keeps it.
(check-that "an entry under plugin: with a well-formed name is accepted"
  (if (session-ready?)
      (let* ((mod (resolve-module '(eutopia session)))
             (open* (module-ref mod 'session-open))
             (append* (module-ref mod 'session-append))
             (entries (module-ref mod 'session-entries))
             (build (module-ref mod 'session-entry))
             (e-kind (module-ref mod 'entry-kind-of))
             (record (open* (id "plugin-owner") (producer 'user))))
        (append* record (build (list 'kind 'plugin:jobs/running) (list 'content "one")))
        (and (= 1 (length (entries record)))
             (eq? (e-kind (car (entries record))) 'plugin:jobs/running)))
      #f))

;; session.md: "a vector index is built from records, and it can be dropped" — rebuilding it
;; from the same entries answers the same, and a structural query never needed it.
(check-that "an index is rebuilt from records and answers the same"
  (if (need "eutopia-session-query" '(eutopia session-query)
           '(query-index-build query-index-drop query-score query-structural))
      (let* ((q (resolve-module '(eutopia session-query)))
             (build (module-ref q 'query-index-build))
             (drop (module-ref q 'query-index-drop))
             (score (module-ref q 'query-score))
             (structural (module-ref q 'query-structural))
             (es (list (cons "e1" #(1.0 0.0)) (cons "e2" #(0.0 1.0))))
             (qw (vector 1.0 0.0)))
        (build (list 'entries es) (list 'model "m"))
        (let ((before (score (list 'query-vector qw) (list 'limit 1))))
          (drop)
          (let ((rows (structural
                       (list 'entries
                             (list (list (cons 'id "e1") (cons 'session "s")
                                         (cons 'kind 'tool-call) (cons 'time 10)
                                         (cons 'content "deploy failed"))))
                       (list 'where '((kind tool-call))))))
            (build (list 'entries es) (list 'model "m"))
            (let ((after (score (list 'query-vector qw) (list 'limit 1))))
              (and (equal? before after)
                   (equal? '(("s" "e1")) rows))))))
      #f))

;; session.md: "Projection is pure. The same records and the same options yield the same
;; messages."
(check-that "projecting the same record twice yields the same messages"
  (if (need "eutopia-session-projection" '(eutopia session-projection) '(session-project))
      (let* ((open* (module-ref (resolve-module '(eutopia session)) 'session-open))
             (append* (module-ref (resolve-module '(eutopia session)) 'session-append))
             (project (module-ref (resolve-module '(eutopia session-projection)) 'session-project))
             (build (module-ref (resolve-module '(eutopia session)) 'session-entry))
             (record (open* (id "t") (producer 'user)))
             (_ (append* record (build (kind 'task) (content "x") (producer 'user))))
             (a (project record (window 200000) (task "t")))
             (b (project record (window 200000) (task "t"))))
        (equal? a b))
      #f))


;; session.md §Record entries: "A compact entry names a range of surface positions as a
;; start and an end. Both are inclusive, both count from the beginning of the surface, and
;; the first position is 1."
(check-that "a compact entry replaces the positions its range names"
  (if (need "eutopia-session-projection" '(eutopia session-projection) '(session-project))
      (let* ((open* (module-ref (resolve-module '(eutopia session)) 'session-open))
             (append* (module-ref (resolve-module '(eutopia session)) 'session-append))
             (project (module-ref (resolve-module '(eutopia session-projection)) 'session-project))
             (build (module-ref (resolve-module '(eutopia session)) 'session-entry))
             (entry-id* (module-ref (resolve-module '(eutopia session)) 'entry-id-of))
             (record (open* (id "t") (producer 'user))))
        (append* record (build (kind 'task) (content "task") (producer 'user)))
        (append* record (build (kind 'reply) (content "one") (producer 'model)))
        (append* record (build (kind 'reply) (content "two") (producer 'model)))
        (append* record (build (kind 'reply) (content "three") (producer 'model)))
        (let ((before (map (lambda (m) (let ((c (assq 'content m))) (and c (cdr c))))
                           (project record (window 200000) (task "t")))))
          ;; The surface is task one two three, so positions 2 and 3 are one and two.
          ;; session.md §The record and the surface: "A `compact` entry, plus the summary as
          ;; an entry" — the summary is written as its own entry and takes their place.
          (append* record (build (kind 'summary) (content "summary") (producer 'model)))
          (append* record (build (kind 'compact)
                                 (content (list (cons 'shadowed (cons 2 3))))
                                 (producer 'system)))
          (let ((after (map (lambda (m) (let ((c (assq 'content m))) (and c (cdr c))))
                            (project record (window 200000) (task "t")))))
            (and (equal? before '("task" "one" "two" "three"))
                 (equal? after '("task" "summary" "three"))
                 ;; The record keeps every message; only the surface stops showing them.
                 (= 6 (length ((module-ref (resolve-module '(eutopia session)) 'session-entries)
                               record)))))))
      #f))

;; session.md §Record entries: "A compact entry names a range of surface positions as a
;; start and an end. Both are inclusive, both count from the beginning of the surface, and
;; the first position is 1."
;;
;; The start and the end are not interchangeable. With a range wide enough that swapping
;; them would move the summary, a projection that read the range backwards shows the
;; summary at the wrong end of the span.
(check-that "the summary takes the range's first position, not its last"
  (if (need "eutopia-session-projection" '(eutopia session-projection) '(session-project))
      (let* ((open* (module-ref (resolve-module '(eutopia session)) 'session-open))
             (append* (module-ref (resolve-module '(eutopia session)) 'session-append))
             (project (module-ref (resolve-module '(eutopia session-projection)) 'session-project))
             (build (module-ref (resolve-module '(eutopia session)) 'session-entry))
             (record (open* (id "t3") (producer 'user))))
        (for-each (lambda (text)
                    (append* record (build (kind 'reply) (content text) (producer 'model))))
                  '("a" "b" "c" "d" "e" "f"))
        ;; Surface: a b c d e f. Range 2..5 covers b c d e; the summary takes position 2.
        (append* record (build (kind 'summary) (content "S") (producer 'model)))
        (append* record (build (kind 'compact)
                               (content (list (cons 'shadowed (cons 2 5))))
                               (producer 'system)))
        (let ((after (map (lambda (m) (let ((c (assq 'content m))) (and c (cdr c))))
                          (project record (window 200000) (task "t3")))))
          ;; Read backwards, the summary would sit at position 5 and c d would survive.
          (equal? after '("a" "S" "f"))))
      #f))

;; session.md §Projection: "The projection applies each `compact` entry in the order the
;; entries were written. A compact entry's positions refer to the surface as it stood when
;; the entry was written, so a later compaction sees what an earlier one left."
(check-that "a later compaction sees the surface the earlier one left"
  (if (need "eutopia-session-projection" '(eutopia session-projection) '(session-project))
      (let* ((open* (module-ref (resolve-module '(eutopia session)) 'session-open))
             (append* (module-ref (resolve-module '(eutopia session)) 'session-append))
             (project (module-ref (resolve-module '(eutopia session-projection)) 'session-project))
             (build (module-ref (resolve-module '(eutopia session)) 'session-entry))
             (record (open* (id "t2") (producer 'user))))
        (for-each (lambda (text)
                    (append* record (build (kind 'reply) (content text) (producer 'model))))
                  '("a" "b" "c" "d"))
        ;; First: drop positions 1 and 2, leaving S1 in their place. The surface is S1 c d.
        (append* record (build (kind 'summary) (content "S1") (producer 'model)))
        (append* record (build (kind 'compact)
                               (content (list (cons 'shadowed (cons 1 2))))
                               (producer 'system)))
        ;; Second: drop position 2 of that surface — "c". A range read against the original
        ;; surface would name "b", which is already gone.
        (append* record (build (kind 'summary) (content "S2") (producer 'model)))
        (append* record (build (kind 'compact)
                               (content (list (cons 'shadowed (cons 2 2))))
                               (producer 'system)))
        (let ((after (map (lambda (m) (let ((c (assq 'content m))) (and c (cdr c))))
                          (project record (window 200000) (task "t2")))))
          (equal? after '("S1" "S2" "d"))))
      #f))

;;; ===========================================================================
;;; tools.md — what the agent may call
;;; ===========================================================================

;;; The registry and the call protocol are one component, and they live in one
;;; repository: `eutopia-tools`. This repository used to carry a second module of
;;; the same name, which shadowed the real one whenever both source roots were on
;;; the load path — whichever came first silently won.
;;;
;;; Two situations are correct and this invariant distinguishes them from the
;;; wrong one. Alone, this repository resolves no `(eutopia tools)` at all. With
;;; the owning repository on the path, the module resolves to it. What is
;;; forbidden is a look-alike here, which would make the answer depend on path
;;; order.
(check-that "the core ships no second module under the registry's name"
  ;; The file is searched for rather than reached through a module, because a module loaded
  ;; through a profile is reached by a path that names the profile, not the package that
  ;; provided it. The symlink is followed before the question is asked: a profile's path is
  ;; not a second module, and asking where a file came from without following it answers for
  ;; the profile instead.
  (let ((file (search-path %load-path "eutopia/tools.scm")))
    (cond ((not file) #t)
          (else (let ((real (or (false-if-exception (canonicalize-path file)) file)))
                  (and (string-contains real "eutopia-tools") #t))))))


;;; ===========================================================================
;;; agent.md — the registry, the loop, and the text contributors
;;; ===========================================================================

;; agent.md: "The registry does not drive." and "A creation is a transaction."
(check-that "the agent registry has no operation that drives, and creation is a transaction"
  (if (need "eutopia-agent" '(eutopia agent) '(agent-register agent-create agent-lookup))
      (and (not (exports? '(eutopia agent) 'agent-run))
           (not (exports? '(eutopia agent) 'agent-loop))
           (exports? '(eutopia agent-loop) 'agent-loop-start))
      #f))

;; agent.md: "An instance may hold several agents."
(check-that "the registry holds several agents, not one"
  (if (need "eutopia-agent" '(eutopia agent) '(agent-register agent-list))
      (let* ((reg (module-ref (resolve-module '(eutopia agent)) 'agent-register))
             (list* (module-ref (resolve-module '(eutopia agent)) 'agent-list)))
        (reg (agent (id 'a) (session 's1) (role 'executor)))
        (reg (agent (id 'b) (session 's2) (role 'orchestrator)))
        (>= (length (list*)) 2))
      #f))


;; agent.md: "Contributing text is not assembling a prompt. Neither component builds the
;; prompt... They add to the context; the assembler reads from it."
(check-that "the text contributors do not assemble a prompt"
  (if (need "eutopia-agent-instructions" '(eutopia agent-instructions)
           '(agent-instructions-load agent-instructions-contribute))
      (and (not (exports? '(eutopia agent-instructions) 'assemble-prompt))
           (not (exports? '(eutopia agent-instructions) 'build-prompt))
           ;; The assembler is the component's, reached through its key: the module must
           ;; not hand a contributor a way to build a prompt by importing it.
           (and (not (exports? '(eutopia system-prompt) 'system-prompt-assemble))
                (let ((iface (resolve-interface '(eutopia system-prompt))))
                  (if (module-variable iface 'system-prompt-service) #t #f))))
      #f))

;;; ===========================================================================
;;; model.md — the provider-neutral call
;;; ===========================================================================

;; model.md: "The model layer does not know tools exist. It returns a `tool-call-block`;
;; interpreting it belongs to `agent-loop`."
(check-that "the model layer returns a tool call as a value and does not dispatch it"
  (if (need "eutopia-llm" '(eutopia llm) '(llm-call tool-call-block))
      (and (not (exports? '(eutopia llm) 'llm-execute-tool))
           (not (exports? '(eutopia llm) 'llm-dispatch)))
      #f))

;; model.md: "An error is one of a closed set — refused, rate-limited, context-too-long,
;; transport failure — never a provider's prose passed through."
(check-that "a call reports one of a closed set of failures"
  (if (need "eutopia-llm" '(eutopia llm) '(llm-call closed-failure-kinds failure-kind-of))
      (let* ((mod (resolve-module '(eutopia llm)))
             (call (module-ref mod 'llm-call))
             (kinds (module-ref mod 'closed-failure-kinds))
             (kind-of (module-ref mod 'failure-kind-of))
             ;; no provider configured: a transport failure, from the closed set.
             (f (call '())))
        (and (memq (kind-of f) (kinds))
             (equal? (sort (map symbol->string (kinds)) string<?)
                     '("context-too-long" "rate-limited" "refused" "transport"))))
      #f))

;; `failure?' and `make-failure' come out of `define-record-type' as macros, so they are
;; reachable from source that names them and not through `module-ref'. The accessor is a
;; procedure, so a test asks for the kind and treats a raise as "not a failure".
(define (failure-kind* value mod)
  "The failure kind VALUE carries, or #f when VALUE is not a failure."
  (catch #t
    (lambda () ((module-ref mod 'failure-kind-of) value))
    (lambda (key . args) #f)))

;;; ===========================================================================
;;; model.md — the window, and retry
;;; ===========================================================================

;; model.md §The window of a model: "The window arrives with the configuration, and this
;; layer holds the only default... The configuration names the model and the window it
;; accepts, together."
(check-that "the configured window is the one that travels with the request"
  (if (need "eutopia-llm" '(eutopia llm) '(llm-call llm-configure! llm-window))
      (let* ((mod (resolve-module '(eutopia llm)))
             (call (module-ref mod 'llm-call))
             (configure! (module-ref mod 'llm-configure!))
             (seen '()))
        (configure! (lambda (request)
                      (set! seen request)
                      (list 'reply))
                    (list 'window 1048576))
        ;; A caller that restates the window changes nothing: the configuration is the source.
        (call (list (list 'messages '()) (list 'window 999)))
        (equal? (let ((p (assq 'window seen))) (and p (cdr p))) 1048576))
      #f))

;; protocol.md §Models: "session-select-model sets one session's model ... A session-level
;; choice overrides it for that session." The session's choice travels with the call, so a
;; request-level model is what the format receives; a call that names none uses the
;; configured model. Both halves are asserted, because "the configured one still applies"
;; is what makes the override an override rather than a replacement.
(check-that "a call's own model wins over the configured one, and a call without one uses the configured"
  (if (need "eutopia-llm" '(eutopia llm)
            '(llm-register-format! llm-build-provider llm-call llm-configure!))
      (let* ((mod (resolve-module '(eutopia llm)))
             (register! (module-ref mod 'llm-register-format!))
             (build (module-ref mod 'llm-build-provider))
             (call (module-ref mod 'llm-call))
             (configure! (module-ref mod 'llm-configure!))
             (seen '()))
        (register! 'scripted-model
                   (lambda (request)
                     (set! seen (let ((p (assq 'model request))) (and p (cdr p))))
                     (list 'reply)))
        (configure! (build (list (list 'format 'scripted-model)
                                 (list 'endpoint "https://example.invalid/v1")
                                 (list 'model "configured-model"))))
        (apply call (list (list 'messages '())))
        (let ((configured seen))
          (apply call (list (list 'messages '())
                            (list 'model "chosen-model")))
          (and (equal? configured "configured-model")
               (equal? seen "chosen-model"))))
      #f))

;; model.md: "when the configuration does not state one, this layer's own applies. No other
;; component has a default that could disagree with it."
(check-that "an unconfigured window falls back to this layer's own default"
  (if (need "eutopia-llm" '(eutopia llm) '(llm-call llm-configure! llm-window))
      (let* ((mod (resolve-module '(eutopia llm)))
             (call (module-ref mod 'llm-call))
             (configure! (module-ref mod 'llm-configure!))
             (window-of (module-ref mod 'llm-window))
             (seen '()))
        (configure! (lambda (request)
                      (set! seen request)
                      (list 'reply))
                    '())
        (let ((w (window-of)))
          (call (list (list 'messages '())))
          (and (integer? w)
               (> w 0)
               (equal? (let ((p (assq 'window seen))) (and p (cdr p))) w))))
      #f))

;; model.md §The interface: "A call yields a stream of events and one final message. A caller
;; that ignores the stream still gets the message; a caller that renders tokens as they arrive
;; uses the events." The events come from the format as it produces them, so they reach the
;; caller through the handler the call is given.
(check-that "a call publishes the format's deltas to the handler it is given"
  (let* ((mod (resolve-module '(eutopia llm)))
         (call (module-ref mod 'llm-call))
         (configure! (module-ref mod 'llm-configure!))
         (build (module-ref mod 'llm-build-provider))
         (register! (module-ref mod 'llm-register-format!))
         (seen '()))
    (register!
     'scripted-stream
     (lambda (request)
       (let ((emit (and (list? request) (assq 'on-event request))))
         (when emit ((cdr emit) (list 'text "hel")))
         (when emit ((cdr emit) (list 'text "lo"))))
       (llm-message (list 'role 'assistant) (list 'content (list (text-block "hello"))))))
    (configure! (build (list (list 'format 'scripted-stream)
                             (list 'endpoint "https://example.invalid/v1")
                             (list 'model "scripted"))))
    (let ((message (apply call (list (list 'messages '())
                                     (list 'on-event (lambda (event)
                                                       (set! seen (cons event seen))))))))
      (and message
           (equal? (map cadr (filter (lambda (e) (and (pair? e) (eq? (car e) 'text)))
                                     (reverse seen)))
                   '("hel" "lo"))))))

;; model.md §Streaming and the reply: the format reads the stream, and the surface that wants
;; text as it arrives receives it while the read is still going. The read takes a port, so a
;; string is an endpoint and the order is checkable without a server.
(check-that "the stream is published as it is read, not after"
  (let* ((formats (resolve-module '(eutopia llm formats)))
         (read-stream (module-ref formats 'read-stream))
         (port (open-input-string
                (string-append
                 "data: {\"choices\":[{\"delta\":{\"content\":\"hel\"}}]}\n\n"
                 "data: {\"choices\":[{\"delta\":{\"content\":\"lo\"}}]}\n\n"
                 "data: [DONE]\n\n")))
         (seen '()))
    (read-stream port (lambda (event) (set! seen (cons event seen))))
    (equal? (reverse seen) '((text "hel") (text "lo")))))

;; model.md §Providers: "A provider is an entry in `config`, not a component" ... "The format
;; is registered, not hard-coded" and "This layer holds a table of formats, and a module in
;; another repository adds one." A provider is therefore not handed in as a procedure by the
;; caller: it is built from what the entry says, which is the only reason a document can carry
;; one at all.
(check-that "a provider is built from the format the configuration names"
  (if (need "eutopia-llm" '(eutopia llm)
            '(llm-register-format! llm-build-provider llm-call llm-configure!))
      (let* ((mod (resolve-module '(eutopia llm)))
             (register! (module-ref mod 'llm-register-format!))
             (build (module-ref mod 'llm-build-provider))
             (call (module-ref mod 'llm-call))
             (configure! (module-ref mod 'llm-configure!)))
        (register! 'scripted
                   (lambda (request)
                     (list 'reply (assq 'endpoint request) (assq 'model request))))
        (configure! (build (list (list 'format 'scripted)
                                 (list 'endpoint "https://example.invalid/v1")
                                 (list 'model "test-model"))))
        (let ((reply (call (list (list 'messages '())))))
          (and (pair? reply)
               (eq? (car reply) 'reply)
               ;; The entry's values travel with the request: which path to send to is part
               ;; of what the format fixes, so a format that never sees them cannot fix it.
               (equal? (cadr reply) (cons 'endpoint "https://example.invalid/v1"))
               (equal? (caddr reply) (cons 'model "test-model")))))
      #f))

;; model.md §Providers: "chat-completion | /chat/completions | Messages with roles; tools as a
;; flat list". The format turns the harness's vocabulary into that request.
(check-that "chat-completion builds the request the endpoint expects"
  (let ((mod (resolve-module '(eutopia llm formats))))
    (if (not (module-defined? mod 'chat-completion-request))
        #f
        (let* ((llm-mod (resolve-module '(eutopia llm)))
               (llm-message (module-ref llm-mod 'llm-message))
               (text-block (module-ref llm-mod 'text-block))
               (build (module-ref mod 'chat-completion-request))
               (request (build (list (cons 'endpoint "https://example.invalid/v1")
                                     (cons 'model "test-model")
                                     (cons 'credential "sk-test")
                                     (cons 'messages
                                           (list (llm-message (list 'role 'user)
                                                              (list 'content
                                                                    (list (text-block "hi"))))))
                                     (cons 'tools '())))))
          (and (string=? (cdr (assq 'uri request)) "https://example.invalid/v1/chat/completions")
               (let ((body (cdr (assq 'body request))))
                 (and (equal? (assq 'model body) (cons 'model "test-model"))
                      (pair? (assq 'messages body))))
               (equal? (assq 'Authorization (cdr (assq 'headers request)))
                       (cons 'Authorization "Bearer sk-test")))))))

;; model.md §Streaming and the reply: "a field the format has no value for is omitted, not sent
;; as a value that is not one". An endpoint that receives `tools` expects an array, so a request
;; with no tools leaves the field out — sending `false` is refused.
(check-that "a request with no tools omits the field"
  (let ((mod (resolve-module '(eutopia llm formats))))
    (if (not (module-defined? mod 'chat-completion-request))
        #f
        (let* ((build (module-ref mod 'chat-completion-request))
               (body (cdr (assq 'body (build (list (cons 'endpoint "https://e.invalid/v1")
                                                   (cons 'model "m")
                                                   (cons 'credential "k")
                                                   (cons 'messages '())
                                                   (cons 'tools '())))))))
          (and (not (assq 'tools body))
               #t)))))

;; model.md §Streaming: the format reads the reply as a stream unless the entry says `no`, so
;; the request asks for one. An endpoint that is not asked to stream still answers
;; `text/event-stream`, but without a `charset`, and the client then decodes `text/*` as
;; ISO-8859-1 — the bytes are wrong before any reader sees them.
(check-that "a request that will read a stream asks for one"
  (let ((mod (resolve-module '(eutopia llm formats))))
    (if (not (module-defined? mod 'chat-completion-request))
        #f
        (let* ((build (module-ref mod 'chat-completion-request))
               (base (list (cons 'endpoint "https://example.invalid/v1")
                           (cons 'model "m")
                           (cons 'credential "k")
                           (cons 'messages '())
                           (cons 'tools '())))
               (streaming (cdr (assq 'body (build base))))
               (quiet (cdr (assq 'body
                                 (build (append base (list (cons 'stream 'no))))))))
          (and (equal? (assq 'stream streaming) (cons 'stream #t))
               (not (assq 'stream quiet)))))))

;; model.md §Streaming: "SSE is UTF-8 whatever the response says". The client's own default for
;; a `text/*` body with no `charset` is ISO-8859-1, which turns every UTF-8 byte of a non-ASCII
;; reply into one Latin-1 character. The reader sets the encoding instead of trusting the header.
(check-that "a body port is read as UTF-8, whatever the header said"
  (let ((mod (resolve-module '(eutopia llm formats))))
    (if (not (module-defined? mod 'utf8-port))
        #f
        (let* ((fix (module-ref mod 'utf8-port))
               (path (string-append (or (getenv "TMPDIR") "/tmp")
                                    "/eutopia-utf8-port")))
          (catch #t
            (lambda ()
              (call-with-output-file path
                (lambda (out)
                  (set-port-encoding! out "utf-8")
                  (display "中文测试 café" out)))
              (let ((in (open-file path "r")))
                ;; What the client did before this module touched it.
                (set-port-encoding! in "iso-8859-1")
                (let* ((port (fix in))
                       (text (read-string port)))
                  (close-port in)
                  (delete-file path)
                  (and (eq? port in) (string=? text "中文测试 café")))))
            (lambda _ #f))))))

;; model.md: "A message is a sequence of content blocks." A reply is read into that, so
;; nothing above this layer sees the provider's shape.
(check-that "a reply becomes the harness's message vocabulary"
  (let ((mod (resolve-module '(eutopia llm formats))))
    (if (not (module-defined? mod 'chat-completion-reply))
        #f
        (let* ((llm-mod (resolve-module '(eutopia llm)))
               (read-reply (module-ref mod 'chat-completion-reply))
              (message-role (module-ref llm-mod 'message-role))
              (message-content (module-ref llm-mod 'message-content))
              (block-text (module-ref llm-mod 'block-text))
              (wire '((id . "x") (object . "chat.completion")
                      (choices . (((index . 0)
                                   (message . ((role . "assistant")
                                               (content . "the answer")))))))))
          (let ((message (read-reply wire)))
            (and (equal? (message-role message) 'assistant)
                 (equal? (apply string-append
                                (filter-map block-text (message-content message)))
                         "the answer")))))))

;; model.md: "An error is one of a closed set — refused, rate-limited, context-too-long,
;; transport failure — never a provider's prose passed through."
(check-that "an error reply is reported as a kind, not as prose"
  (let ((mod (resolve-module '(eutopia llm formats))))
    (if (not (module-defined? mod 'chat-completion-status))
        #f
        (let ((kind-of (module-ref mod 'chat-completion-status)))
          (and (eq? (kind-of 429) 'rate-limited)
               (eq? (kind-of 400) 'refused)
               (eq? (kind-of 401) 'refused)
               (eq? (kind-of 500) 'transport))))))

;; model.md §Providers: "An entry that names none gets the built-in module" — a document that
;; asks for `chat-completion` must work without saying where the format lives. A registry that
;; nothing fills is a registry of nothing, and an instance document is read, not run.
(check-that "an entry that names no formats module gets the built-in one"
  (let ((mod (resolve-module '(eutopia llm))))
    (let ((build (module-ref mod 'llm-build-provider)))
      (procedure?
       (build (list (list 'format 'chat-completion)
                    (list 'endpoint "https://example.invalid/v1")
                    (list 'model "m")
                    (list 'credential "k")))))))

;; model.md: "A named module that cannot be found is an error before anything runs, and it names
;; the module."
(check-that "a formats module that cannot be found is an error naming it"
  (let ((mod (resolve-module '(eutopia llm))))
    (let ((build (module-ref mod 'llm-build-provider)))
      (catch 'llm-no-formats-module
        (lambda ()
          (build (list (list 'format 'chat-completion)
                       (list 'formats-module '((nobody provides this)))
                       (list 'endpoint "https://example.invalid/v1")
                       (list 'model "m")
                       (list 'credential "k")))
          #f)
        (lambda (key module . rest) (equal? module '(nobody provides this)))))))

;; model.md §Providers: "`(auth-header \"x-api-key\")` ... when the vendor differs". A vendor
;; that wants its own header is a value, not a new format.
(check-that "a named auth header replaces the default"
  (let* ((mod (resolve-module '(eutopia llm formats)))
         (build (module-ref mod 'chat-completion-request))
         (req (build (list (cons 'endpoint "https://example.invalid/v1")
                           (cons 'model "m")
                           (cons 'credential "k")
                           (cons 'auth 'api-key)
                           (cons 'auth-header "x-api-key")
                           (cons 'messages '())
                           (cons 'tools '()))))
         (headers (cdr (assq 'headers req))))
    (and (equal? (assq 'x-api-key headers) (cons 'x-api-key "k"))
         (not (assq 'Authorization headers)))))

;; model.md: "`(auth-query \"key\")` ... when the vendor differs" — the value travels in the URL.
(check-that "a named auth query carries the credential in the uri"
  (let* ((mod (resolve-module '(eutopia llm formats)))
         (build (module-ref mod 'chat-completion-request))
         (req (build (list (cons 'endpoint "https://example.invalid/v1")
                           (cons 'model "m")
                           (cons 'credential "k")
                           (cons 'auth 'api-key)
                           (cons 'auth-query "key")
                           (cons 'messages '())
                           (cons 'tools '())))))
    (equal? (cdr (assq 'uri req))
            "https://example.invalid/v1/chat/completions?key=k")))

;; model.md: "`oauth` ... the same slot as an `api-key`: a bearer token unless the entry names
;; another". The two forms differ in who obtains the value, not in how it travels.
(check-that "an oauth token travels where an api-key would"
  (let* ((mod (resolve-module '(eutopia llm formats)))
         (build (module-ref mod 'chat-completion-request))
         (req (build (list (cons 'endpoint "https://example.invalid/v1")
                           (cons 'model "m")
                           (cons 'credential "tok")
                           (cons 'auth 'oauth)
                           (cons 'messages '())
                           (cons 'tools '())))))
    (equal? (assq 'Authorization (cdr (assq 'headers req)))
            (cons 'Authorization "Bearer tok"))))

;; session.md §Record entries: "A `tool-result` entry names the call it answers ... Without the
;; identifier the result cannot be attached to its request." The wire wants that identifier back.
(check-that "a tool result reaches the wire with the call it answers"
  (let* ((formats (resolve-module '(eutopia llm formats)))
         (llm (resolve-module '(eutopia llm)))
         (wire (module-ref formats 'message->wire))
         (message (module-ref llm 'llm-message))
         (result-block (module-ref llm 'tool-result-block))
         (m (message (list 'role 'tool)
                     (list 'content (list (result-block (list 'id "call-1")
                                                        (list 'content "done")))))))
    (equal? (wire m)
            (list (cons "role" "tool")
                  (cons "tool_call_id" "call-1")
                  (cons "content" "done")))))

;; model.md §What this layer does not know: the layer returns a tool-call block and does not
;; execute it; what a provider needs back is the assistant turn that asked — a message with
;; `tool_calls` — and a tool message with no call to attach it to is refused. The call
;; crosses as an entry of `tool_calls`: `function.name` a string, and the arguments a JSON
;; *string* the provider reads. A block handed to `tool-call->wire` in place of the call's
;; fields, or `content: false` where the wire wants null, fails here.
(check-that "a message carrying a tool call reaches the wire as tool_calls"
  (let* ((formats (resolve-module '(eutopia llm formats)))
         (llm (resolve-module '(eutopia llm)))
         (wire (module-ref formats 'message->wire))
         (to-json (module-ref formats 'to-json))
         (message (module-ref llm 'llm-message))
         (call-block (module-ref llm 'tool-call-block))
         (m (message (list 'role 'assistant)
                     (list 'content (list (call-block (list 'id "call-1")
                                                      (list 'name 'terminal)
                                                      (list 'arguments '((command . "echo hi"))))))))
         (out (to-json (wire m)))
         (content (assoc "content" out))
         (calls (cdr (assoc "tool_calls" out)))
         (call (vector-ref calls 0))
         (fn (cdr (assoc "function" call))))
    (and (equal? (cdr content) 'null)
         (equal? (cdr (assoc "id" call)) "call-1")
         (equal? (cdr (assoc "type" call)) "function")
         (equal? (cdr (assoc "name" fn)) "terminal")
         (equal? (cdr (assoc "arguments" fn)) "{\"command\":\"echo hi\"}"))))

;; model.md §Providers: the arguments of a call are a JSON *string* the provider parses, and
;; a tool's arguments may nest — patch carries a list of `{old,new}` objects.  The request
;; body goes through to-json as a whole, but a call's arguments string is written by
;; tool-call->wire alone: scm->json-string on the raw alist choked on the nested list
;; (string->list on (new . "bbb")) and the next model call in the tool loop failed.
(check-that "nested tool arguments reach the wire as a JSON string the provider can parse"
  (let* ((formats (resolve-module '(eutopia llm formats)))
         (llm (resolve-module '(eutopia llm)))
         (wire (module-ref formats 'message->wire))
         (to-json (module-ref formats 'to-json))
         (message (module-ref llm 'llm-message))
         (call-block (module-ref llm 'tool-call-block))
         (m (message (list 'role 'assistant)
                     (list 'content
                           (list (call-block
                                  (list 'id "call-2")
                                  (list 'name 'patch)
                                  (list 'arguments '((path . "a.txt")
                                                     (replacements ((old . "a") (new . "b"))))))))))
         (out (to-json (wire m)))
         (calls (cdr (assoc "tool_calls" out)))
         (call (vector-ref calls 0))
         (fn (cdr (assoc "function" call)))
         (args (cdr (assoc "arguments" fn))))
    (and (string? args)
         (string-contains args "\"path\":\"a.txt\"")
         (string-contains args "\"replacements\":[{\"old\":\"a\",\"new\":\"b\"}]")
         #t)))


;; model.md §Providers: the format table. Each of these fixes a path and a shape; the builder
;; and the reader are functions of data, which is what lets them be checked without an endpoint.
(check-that "responses builds its request"
  (let ((m (resolve-module '(eutopia llm formats))))
    (if (not (module-defined? m 'responses-request))
        #f
        (let* ((build (module-ref m 'responses-request))
               (req (build (list (cons 'endpoint "https://e.invalid/v1")
                                 (cons 'model "m")
                                 (cons 'credential "k")
                                 (cons 'messages '())
                                 (cons 'tools '())))))
          (and (equal? (cdr (assq 'uri req)) "https://e.invalid/v1/responses")
               (equal? (cdr (assq 'model (cdr (assq 'body req)))) "m"))))))

(check-that "a responses reply becomes the harness's message vocabulary"
  (let ((m (resolve-module '(eutopia llm formats))))
    (if (not (module-defined? m 'responses-reply))
        #f
        (let* ((read-reply (module-ref m 'responses-reply))
               (llm (resolve-module '(eutopia llm)))
               (msg (read-reply '((output . (((type . "message")
                                              (content . (((type . "output_text")
                                                           (text . "hi")))))))))))
          (equal? (apply string-append
                         (filter-map (module-ref llm 'block-text)
                                     ((module-ref llm 'message-content) msg)))
                  "hi")))))

(check-that "anthropic builds its request with its version header"
  (let ((m (resolve-module '(eutopia llm formats))))
    (if (not (module-defined? m 'anthropic-request))
        #f
        (let* ((build (module-ref m 'anthropic-request))
               (req (build (list (cons 'endpoint "https://e.invalid/v1")
                                 (cons 'model "m")
                                 (cons 'credential "k")
                                 (cons 'messages '())
                                 (cons 'tools '()))))
               (headers (cdr (assq 'headers req))))
          (and (equal? (cdr (assq 'uri req)) "https://e.invalid/v1/messages")
               (equal? (cdr (assq 'anthropic-version headers)) "2023-06-01")
               (equal? (cdr (assq 'x-api-key headers)) "k"))))))

(check-that "an anthropic reply becomes the harness's message vocabulary"
  (let ((m (resolve-module '(eutopia llm formats))))
    (if (not (module-defined? m 'anthropic-reply))
        #f
        (let* ((read-reply (module-ref m 'anthropic-reply))
               (llm (resolve-module '(eutopia llm)))
               (msg (read-reply '((content . (((type . "text") (text . "hi"))))))))
          (equal? (apply string-append
                         (filter-map (module-ref llm 'block-text)
                                     ((module-ref llm 'message-content) msg)))
                  "hi")))))

(check-that "google builds its request with the model in the path and the key in the query"
  (let ((m (resolve-module '(eutopia llm formats))))
    (if (not (module-defined? m 'google-request))
        #f
        (let* ((build (module-ref m 'google-request))
               (req (build (list (cons 'endpoint "https://e.invalid/v1beta")
                                 (cons 'model "gemini-test")
                                 (cons 'credential "k")
                                 (cons 'messages '())
                                 (cons 'tools '())))))
          (equal? (cdr (assq 'uri req))
                  "https://e.invalid/v1beta/models/gemini-test:generateContent?key=k")))))

(check-that "a google reply becomes the harness's message vocabulary"
  (let ((m (resolve-module '(eutopia llm formats))))
    (if (not (module-defined? m 'google-reply))
        #f
        (let* ((read-reply (module-ref m 'google-reply))
               (llm (resolve-module '(eutopia llm)))
               (msg (read-reply '((candidates . (((content . ((parts . (((text . "hi")))))))))))))
          (equal? (apply string-append
                         (filter-map (module-ref llm 'block-text)
                                     ((module-ref llm 'message-content) msg)))
                  "hi")))))

;; model.md §Providers: "A reference with no resolver installed is an error that names it, not
;; a value." A prefix is a statement about where the value lives, and guessing is what the
;; prefixes exist to avoid.
(check-that "a credential reference with no resolver is an error naming it"
  (let* ((mod (resolve-module '(eutopia llm)))
         (build (module-ref mod 'llm-build-provider))
         (provider (build (list (list 'format 'chat-completion)
                                (list 'endpoint "https://example.invalid/v1")
                                (list 'model "m")
                                (list 'credential "keyring:deepseek/api-key")))))
    (catch 'llm-no-resolver
      (lambda ()
        (provider (list (cons 'messages '()) (cons 'tools '())))
        #f)
      (lambda (key reference . rest) (equal? reference "keyring:deepseek/api-key")))))

;; model.md §Finding which format an endpoint speaks: "`(format auto)` is a statement, not a
;; default ... each built-in format is tried against the endpoint with the model the entry
;; names, and the format that serves it is held." A format that answers is held; one that does
;; not is passed over, and the entry runs speaking the one that did.
(check-that "auto holds the format that serves the model"
  (if (need "eutopia-llm" '(eutopia llm)
            '(llm-register-format! llm-build-provider llm-resolved-formats llm-call llm-configure!))
      (let* ((mod (resolve-module '(eutopia llm)))
             (register! (module-ref mod 'llm-register-format!))
             (build (module-ref mod 'llm-build-provider))
             (resolved (module-ref mod 'llm-resolved-formats))
             (call (module-ref mod 'llm-call))
             (configure! (module-ref mod 'llm-configure!)))
        (register! 'speaks
                   (lambda (request) (list 'reply 'speaks)))
        (register! 'silent
                   (lambda (request) (throw 'http-error 404)))
        (let ((provider (build (list (list 'format 'auto)
                                     (list 'formats '(silent speaks))
                                     (list 'endpoint "https://example.invalid/v1")
                                     (list 'model "m")))))
          (configure! provider)
          (let ((reply (call (list (list 'messages '())))))
            (and (equal? reply '(reply speaks))
                 (equal? (let ((p (assoc "https://example.invalid/v1" (resolved) string=?)))
                           (and p (cdr p)))
                         'speaks)))))
      #f))

;; model.md: "Ambiguity is a failure, not a tie-break. If more than one format serves the
;; named model, this layer reports which ones did and does not pick one." Two formats answering
;; is not a coin to toss.
(check-that "two formats serving the model is a failure naming both"
  (if (need "eutopia-llm" '(eutopia llm) '(llm-register-format! llm-build-provider))
      (let* ((mod (resolve-module '(eutopia llm)))
             (register! (module-ref mod 'llm-register-format!))
             (build (module-ref mod 'llm-build-provider)))
        (register! 'first (lambda (request) (list 'reply 'first)))
        (register! 'second (lambda (request) (list 'reply 'second)))
        (catch 'llm-ambiguous-format
          (lambda ()
            (build (list (list 'format 'auto)
                         (list 'formats '(first second))
                         (list 'endpoint "https://example.invalid/v2")
                         (list 'model "m")))
            #f)                                  ;; it picked one: a tie-break happened
          (lambda (key . args) #t)))
      #f))

;; model.md: "If none does, it reports what each format said." A probe nothing answers is a
;; failure, and the failure is worth reading: it names what each format replied, so a wrong
;; endpoint and a wrong credential do not look the same.
(check-that "no format answering reports what each one said"
  (if (need "eutopia-llm" '(eutopia llm) '(llm-register-format! llm-build-provider))
      (let* ((mod (resolve-module '(eutopia llm)))
             (register! (module-ref mod 'llm-register-format!))
             (build (module-ref mod 'llm-build-provider)))
        (register! 'dead-a (lambda (request) (throw 'http-error 401)))
        (register! 'dead-b (lambda (request) (throw 'http-error 404)))
        (catch 'llm-no-format
          (lambda ()
            (build (list (list 'format 'auto)
                         (list 'formats '(dead-a dead-b))
                         (list 'endpoint "https://example.invalid/v3")
                         (list 'model "m")))
            #f)
          (lambda (key . args) #t)))
      #f))

;; model.md: "A format whose shape is not built in is written by whoever needs it" — a name
;; nobody registered is not a format, and this layer does not choose one to try instead. It is
;; an error where the provider is built, because a provider that cannot be built must not
;; exist as one that quietly speaks something else.
(check-that "a format nobody registered is an error, not a fallback"
  (if (need "eutopia-llm" '(eutopia llm) '(llm-build-provider))
      (let* ((mod (resolve-module '(eutopia llm)))
             (build (module-ref mod 'llm-build-provider)))
        (catch 'llm-unknown-format
          (lambda ()
            (build (list (list 'format 'nobody-registered-this)))
            #f)                                   ;; it built: a fallback happened
          (lambda (key . args) #t)))
      #f))

;; model.md §The window of a model: "Zero, a negative and a non-integer window are reported
;; when the configuration is read, not when a call is made."
(check-that "a window that is not a positive integer is reported"
  (if (need "eutopia-llm" '(eutopia llm) '(llm-configure! llm-window))
      (let* ((mod (resolve-module '(eutopia llm)))
             (configure! (module-ref mod 'llm-configure!))
             (window-of (module-ref mod 'llm-window))
             (reported? (lambda (w)
                          (catch #t
                            (lambda () (configure! (lambda (r) (list 'reply)) (list 'window w))
                                      (window-of)
                                      #f)
                            (lambda (key . args) #t)))))
        (and (reported? 0)
             (reported? -1)
             (reported? 1.5)))
      #f))

;; model.md §Retry: "rate-limited | Yes, after a delay".
(check-that "a rate-limited call is retried"
  (if (need "eutopia-llm" '(eutopia llm) '(llm-call llm-configure!))
      (let* ((mod (resolve-module '(eutopia llm)))
             (call (module-ref mod 'llm-call))
             (configure! (module-ref mod 'llm-configure!))
             (attempts 0))
        (configure! (lambda (request)
                      (set! attempts (+ attempts 1))
                      (if (< attempts 2)
                          (throw 'rate-limited "slow down")
                          (list 'reply)))
                    (list 'window 1048576))
        (let ((r (call (list (list 'messages '())))))
          (and (equal? r '(reply)) (= attempts 2))))
      #f))

;; model.md §Retry: "refused | No" and "context-too-long | No — the request is unchanged;
;; making it smaller is the caller's work".
(check-that "a refused or too-long call is not retried"
  (if (need "eutopia-llm" '(eutopia llm) '(llm-call llm-configure! failure-kind-of))
      (let* ((mod (resolve-module '(eutopia llm)))
             (call (module-ref mod 'llm-call))
             (configure! (module-ref mod 'llm-configure!))
             (attempts-of (lambda (kind)
                            (let ((n 0))
                              (configure! (lambda (request)
                                            (set! n (+ n 1))
                                            (throw kind "no"))
                                          (list 'window 1048576))
                              (let ((r (call (list (list 'messages '())))))
                                (and (failure-kind* r mod) (cons n (failure-kind* r mod))))))))
        (and (equal? (attempts-of 'refused) (cons 1 'refused))
             (equal? (attempts-of 'context-too-long) (cons 1 'context-too-long))))
      #f))

;; model.md §Retry: "A call is attempted at most three times."
(check-that "a call is attempted at most three times"
  (if (need "eutopia-llm" '(eutopia llm) '(llm-call llm-configure!))
      (let* ((mod (resolve-module '(eutopia llm)))
             (call (module-ref mod 'llm-call))
             (configure! (module-ref mod 'llm-configure!))
             (attempts 0))
        (configure! (lambda (request)
                      (set! attempts (+ attempts 1))
                      (throw 'rate-limited "still slow"))
                    (list 'window 1048576))
        (call (list (list 'messages '())))
        (= attempts 3))
      #f))

;; model.md §Retry: "A retry never repeats a call that produced output."
(check-that "a call that produced output is not retried"
  (if (need "eutopia-llm" '(eutopia llm) '(llm-call llm-configure!))
      (let* ((mod (resolve-module '(eutopia llm)))
             (call (module-ref mod 'llm-call))
             (configure! (module-ref mod 'llm-configure!))
             (attempts 0))
        (configure! (lambda (request)
                      (set! attempts (+ attempts 1))
                      (let ((emit (let ((p (assq 'on-event request))) (and p (cdr p)))))
                        (when emit (emit (list 'text "partial")))
                        (throw 'rate-limited "after output")))
                    (list 'window 1048576))
        (let ((r (call (list (list 'messages '())
                             (list 'on-event (lambda (event) #t))))))
          (and (failure-kind* r mod) (= attempts 1))))
      #f))

;;; ===========================================================================
;;; agent.md — the loop's policy, and compaction
;;; ===========================================================================

;; A record for a loop probe. `session-open` takes keyword fields; the macros that build
;; them live in the session module, so the field lists are written out here.
(define (loop-record)
  ((module-ref (resolve-module '(eutopia session)) 'session-open)
   (list 'id "loop-probe") (list 'producer 'user)))

(define (loop-agent record)
  (list 'agent (list 'id 'loop) (list 'session record)))

;; agent.md §Compaction: "Three numbers come from the instance's `policy`, not from any
;; component's `config`... A deployment that omits `policy` gets `threshold` 0.8,
;; `retain` 0.16 and `target` 20000."
(check-that "the loop reads the three numbers from the policy"
  (if (need "eutopia-agent-loop" '(eutopia agent-loop)
            '(component-provides agent-loop-effect-body))
      (let* ((iface (resolve-interface '(eutopia agent-loop)))
             (policy-value
              (service-ref ((variable-ref (module-variable iface 'agent-loop-service)))
                           'policy-value))
             (defaults '((threshold . 0.8) (retain . 0.16) (target . 20000))))
        (and (equal? (map (lambda (k) (cons k (policy-value '() k)))
                          '(threshold retain target))
                     defaults)
             (equal? (policy-value '((threshold 0.9)) 'threshold) 0.9)
             (equal? (policy-value '((threshold 0.9)) 'target) 20000)))
      #f))

;; agent.md §Compaction: "`retain` is less than `threshold`... so the pair is checked when
;; the policy is read."
(check-that "a policy whose retain reaches its threshold is refused"
  (if (need "eutopia-agent-loop" '(eutopia agent-loop) '(agent-loop-configure!))
      (let ((configure! (module-ref (resolve-module '(eutopia agent-loop))
                                    'agent-loop-configure!)))
        (catch #t
          (lambda ()
            (configure! (list 'provider (lambda (request) (list 'reply)))
                        (list 'window 1048576)
                        (list 'policy '((threshold 0.5) (retain 0.6))))
            #f)
          (lambda (key . args) #t)))
      #f))

;; agent.md §Compaction: "The loop decides when to compact and which range to replace...
;; Compaction executes the replacement; it does not choose it."
(check-that "the loop compacts at the threshold and hands over a range of positions"
  (if (need "eutopia-agent-loop" '(eutopia agent-loop)
            '(agent-loop-configure! agent-loop-start agent-loop-step compaction-of))
      (let* ((mod (resolve-module '(eutopia agent-loop)))
             (configure! (module-ref mod 'agent-loop-configure!))
             (start (module-ref mod 'agent-loop-start))
             (step (module-ref mod 'agent-loop-step))
             (compaction-of (module-ref mod 'compaction-of))
             (record (loop-record))
             (agent (loop-agent record))
             (compacted '()))
        ;; A meter that reports the surface as nearly full, and a compactor that records
        ;; what it was asked to do. The loop's half of the contract is that it asks, at the
        ;; threshold, with a range of surface positions.
        (configure! (list 'provider (lambda (request) (list 'reply)))
                    (list 'window 1000)
                    (list 'tools #f)
                    (list 'compaction
                          (compaction-of
                           (lambda (record window)
                             (list 'pressure (cons 'fraction 0.95)
                                   (cons 'window window)
                                   (cons 'positions '(400 400 400 400))))
                           (lambda (record range trigger target)
                             (set! compacted (cons (list range trigger target) compacted))
                             (list 'compaction-result (cons 'status 'ok))))))
        (start agent (list 'task "grow"))
        (step agent)
        (and (pair? compacted)
             (let ((range (car (car compacted))))
               (and (pair? range)
                    (exact-integer? (car range))
                    (exact-integer? (cdr range))
                    (= 1 (car range))
                    (<= (car range) (cdr range))))))
      #f))

;; agent.md §When the provider refuses for length: "A `context-too-long` failure does not
;; end a run... the loop compacts the range it would have compacted anyway, records the
;; trigger as `overflow`, and calls again."
(check-that "the loop recovers once from a context-too-long failure"
  (if (need "eutopia-agent-loop" '(eutopia agent-loop)
            '(agent-loop-configure! agent-loop-start agent-loop-step compaction-of))
      (let* ((mod (resolve-module '(eutopia agent-loop)))
             (configure! (module-ref mod 'agent-loop-configure!))
             (start (module-ref mod 'agent-loop-start))
             (step (module-ref mod 'agent-loop-step))
             (compaction-of (module-ref mod 'compaction-of))
             (record (loop-record))
             (agent (loop-agent record))
             (calls 0)
             (triggers '()))
        (configure! (list 'provider
                          (lambda (request)
                            (set! calls (+ calls 1))
                            (if (< calls 2)
                                (throw 'context-too-long "too long")
                                (list 'reply))))
                    (list 'window 1000)
                    (list 'tools #f)
                    (list 'compaction
                          (compaction-of
                           (lambda (record window)
                             (list 'pressure (cons 'fraction 0.1)
                                   (cons 'window window) (cons 'positions '(400 400 400))))
                           (lambda (record range trigger target)
                             (set! triggers (cons trigger triggers))
                             (list 'compaction-result (cons 'status 'ok))))))
        (start agent (list 'task "recover"))
        (let ((result (step agent)))
          ;; The run reaches a conclusion rather than ending as a failure, the compaction
          ;; that recovered it carries the overflow trigger, and the model was called twice:
          ;; once that was refused, once after the compaction.
          (and (pair? result)
               (eq? (car result) 'done)
               (pair? (cadr result))
               (eq? (car (cadr result)) 'concluded)
               (member 'overflow triggers)
               (= calls 2))))
      #f))

;; agent.md §When the provider refuses for length: "The loop recovers once. A run that
;; exceeds the window a second time reports `(failed context-too-long)`."
(check-that "a second context-too-long failure ends the run"
  (if (need "eutopia-agent-loop" '(eutopia agent-loop)
            '(agent-loop-configure! agent-loop-start agent-loop-step compaction-of))
      (let* ((mod (resolve-module '(eutopia agent-loop)))
             (configure! (module-ref mod 'agent-loop-configure!))
             (start (module-ref mod 'agent-loop-start))
             (step (module-ref mod 'agent-loop-step))
             (compaction-of (module-ref mod 'compaction-of))
             (record (loop-record))
             (agent (loop-agent record)))
        (configure! (list 'provider (lambda (request) (throw 'context-too-long "still")))
                    (list 'window 1000)
                    (list 'tools #f)
                    (list 'compaction
                          (compaction-of
                           (lambda (record window)
                             (list 'pressure (cons 'fraction 0.1)
                                   (cons 'window window) (cons 'positions '(400 400 400))))
                           (lambda (record range trigger target)
                             (list 'compaction-result (cons 'status 'ok))))))
        (start agent (list 'task "give up"))
        (equal? (step agent) '(done (failed context-too-long))))
      #f))

;;; ===========================================================================


;;; ---------------------------------------------------------------------------
;;; A component states what it provides, its version, and a reader for its service.
;;;
;;; assembly.md §What a component is: a component module exports what it provides, the
;;; version it is, its effect body and its service; an operation reachable by calling the
;;; module is a second interface.
;;; ---------------------------------------------------------------------------

(define (component-contract-holds? module)
  (let ((iface (module-export-list module)))
    ;; assembly.md §What a component is: the module exports what it provides and the
    ;; version it is. `memq` returns the tail, not #t: the harness treats only #t as a pass.
    (and (if (memq 'component-provides iface) #t #f)
         (if (memq 'component-version iface) #t #f))))

(check-that "eutopia-session exports the component contract"
  (component-contract-holds? '(eutopia session)))

(check-that "eutopia-session-persistence exports the component contract"
  (component-contract-holds? '(eutopia session-persistence)))

(check-that "eutopia-session-projection exports the component contract"
  (component-contract-holds? '(eutopia session-projection)))

(check-that "eutopia-session-query exports the component contract"
  (component-contract-holds? '(eutopia session-query)))

(check-that "eutopia-llm exports the component contract"
  (component-contract-holds? '(eutopia llm)))

(check-that "eutopia-loader exports the component contract"
  (component-contract-holds? '(eutopia loader)))

(check-that "eutopia-agent exports the component contract"
  (component-contract-holds? '(eutopia agent)))

(check-that "eutopia-agent-loop exports the component contract"
  (component-contract-holds? '(eutopia agent-loop)))

(check-that "eutopia-system-prompt exports the component contract"
  (component-contract-holds? '(eutopia system-prompt)))

(check-that "eutopia-plugin-manager exports the component contract"
  (component-contract-holds? '(eutopia plugin-manager)))

(check-that "eutopia-hmr exports the component contract"
  (component-contract-holds? '(eutopia hmr)))

(check-that "eutopia-config-manager exports the component contract"
  (component-contract-holds? '(eutopia config-manager)))


;;; ---------------------------------------------------------------------------
;;; Composition and assembly.
;;;
;;; assembly.md: `composition-compose` turns a document into rows with no side effect, and
;;; `assembly-start` turns rows into a running instance. Profile expansion, patch
;;; application, and resolution by name are composition's; the kernel is assembly's.
;;; ---------------------------------------------------------------------------

(check-that "eutopia-composition exports its contract"
  (component-contract-holds? '(eutopia composition)))

(check-that "eutopia-assembly exports its contract"
  (component-contract-holds? '(eutopia assembly)))

(check-that "a document naming components directly composes to those rows"
  (let* ((doc (list (list 'name "probe") (list 'role 'executor)
                    (cons 'components
                          (list (list 'component (list 'id 'llm)
                                      (list 'name 'eutopia-llm)
                                      (list 'version "0.3.6"))))))
         (compose (module-ref (resolve-module '(eutopia composition)) 'composition-compose))
         (row-id (module-ref (resolve-module '(eutopia composition)) 'composition-row-id))
         (rows (compose doc)))
    (and (pair? rows)
         (equal? (row-id (car rows)) 'llm))))

(check-that "a profile expands to its bundles' rows, in the order the bundles are listed"
  (let* ((compose (module-ref (resolve-module '(eutopia composition)) 'composition-compose))
         (row-name (module-ref (resolve-module '(eutopia composition)) 'composition-row-name))
         (rows (compose (list (list 'name "probe") (list 'role 'executor)
                              (list 'profile 'base)))))
    (and (pair? rows)
         ;; The base bundle's first row is the session, which every deployment needs.
         (any (lambda (r) (eq? (row-name r) 'eutopia-session)) rows))))

(check-that "a patch applies once, after every bundle"
  (let* ((compose (module-ref (resolve-module '(eutopia composition)) 'composition-compose))
         (row-id (module-ref (resolve-module '(eutopia composition)) 'composition-row-id))
         (row-config (module-ref (resolve-module '(eutopia composition)) 'composition-row-config))
         ;; The base bundle's llm row carries no config. The patch adds one; the row it
         ;; lands on is the bundle's, so the field proves the patch reached it.
         (doc (list (list 'name "probe") (list 'role 'executor)
                    (list 'profile 'base)
                    (cons 'patch (list (list 'component
                                             (list 'id 'llm)
                                             (list 'config '((window 128000))))))))
         (rows (compose doc))
         (llm (find (lambda (r) (eq? (row-id r) 'llm)) rows)))
    (and llm
         (equal? (row-config llm) '((window 128000))))))

(check-that "a document naming a component no module provides fails before anything starts"
  (let ((outcome (catch #t
                   (lambda ()
                     ((module-ref (resolve-module '(eutopia composition)) 'composition-compose)
                      (list (list 'name "probe") (list 'role 'executor)
                            (cons 'components
                                  (list (list 'component (list 'id 'x)
                                              (list 'name 'eutopia-does-not-exist)
                                              (list 'version "0.1.0")))))))
                   (lambda (key . args) key))))
    (eq? outcome 'composition-missing)))

(check-that "a document that names no instance is a construction error"
  (let ((outcome (catch #t
                   (lambda ()
                     ((module-ref (resolve-module '(eutopia composition)) 'composition-compose)
                      (list (cons 'components
                                  (list (list 'component (list 'id 'llm)
                                              (list 'name 'eutopia-llm)
                                              (list 'version "0.1.0")))))))
                   (lambda (key . args) key))))
    (eq? outcome 'composition-no-instance)))

(check-that "a document that assembles nothing is a construction error"
  (let ((outcome (catch #t
                   (lambda ()
                     ((module-ref (resolve-module '(eutopia composition)) 'composition-compose)
                      (list (list 'name "probe") (list 'role 'executor))))
                   (lambda (key . args) key))))
    (eq? outcome 'composition-no-components)))

(check-that "a row asking for a version the module is not is refused"
  (let ((outcome (catch #t
                   (lambda ()
                     ((module-ref (resolve-module '(eutopia composition)) 'composition-compose)
                      (list (list 'name "probe") (list 'role 'executor)
                            (cons 'components
                                  (list (list 'component (list 'id 'llm)
                                              (list 'name 'eutopia-llm)
                                              (list 'version "9.9.9")))))))
                   (lambda (key . args) key))))
    (eq? outcome 'composition-version-mismatch)))

(check-that "components and profile are alternatives, and writing both is a construction error"
  (let ((outcome (catch #t
                   (lambda ()
                     ((module-ref (resolve-module '(eutopia composition)) 'composition-compose)
                      (list (list 'name "probe") (list 'role 'executor)
                            (cons 'components (list (list 'component (list 'id 'a)
                                                         (list 'name 'eutopia-session)
                                                         (list 'version "0.1.0"))))
                            (list 'profile 'base))))
                   (lambda (key . args) key))))
    (eq? outcome 'composition-alternatives)))

;;; ---------------------------------------------------------------------------
;;; model.md, Streaming: a call returns two values, the reply and the events.
;;;
;;; The events are a value, not only a callback: they arrive in the order the wire produced
;;; them, which is what lets a surface show text while the model is still producing it.
;;; ---------------------------------------------------------------------------

(check-that "a stream's events are a value, in the order the wire produced them"
  (let* ((fmt (resolve-module '(eutopia llm formats)))
         (read-stream (module-ref fmt 'read-stream))
         (delta-event (module-ref fmt 'delta-event))
         (sse (string-append
               "data: {\"choices\":[{\"delta\":{\"content\":\"Hel\"}}]}\n\n"
               "data: {\"choices\":[{\"delta\":{\"content\":\"lo\"}}]}\n\n"
               "data: [DONE]\n\n"))
         (deltas (read-stream (open-input-string sse))))
    (equal? (map delta-event deltas) '((text "Hel") (text "lo")))))

;; model.md §Streaming: every OpenAI-compatible stream carries `"content": null` (the first
;; chunk and the keepalives), and guile-json reads JSON `null` into the symbol `null` — which
;; is truthy in Scheme, so an `(or (field delta 'content) "")` keeps it and the `string-append`
;; that assembles the text dies with `(string null)`. The whole streaming path — the default —
;; was unusable against such an endpoint. The null field is empty, not a crash.
(check-that "a stream whose delta carries content: null assembles, with the null empty"
  (let* ((fmt (resolve-module '(eutopia llm formats)))
         (llm (resolve-module '(eutopia llm)))
         (read-stream (module-ref fmt 'read-stream))
         (assemble-deltas (module-ref fmt 'assemble-deltas))
         (sse (string-append
               "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":null,\"role\":\"assistant\"},\"finish_reason\":null}]}\n\n"
               "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"pong\"},\"finish_reason\":null}]}\n\n"
               "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":null},\"finish_reason\":\"stop\"}]}\n\n"
               "data: [DONE]\n\n"))
         (msg (assemble-deltas (read-stream (open-input-string sse)))))
    (equal? (filter-map (module-ref llm 'block-text) ((module-ref llm 'message-content) msg))
            '("pong"))))

;; model.md §Streaming: a provider may end the stream with a usage chunk whose `choices` is
;; empty (`"choices": []`) — the token counts ride on it. `delta-event` already guards the
;; empty list, `assemble-deltas` did not: `(car choices)` on the usage chunk is `(car '())`.
;; The chunk carries no choice and is skipped, and the text before it still assembles.
(check-that "a stream's trailing usage chunk with empty choices assembles, not crashes"
  (let* ((fmt (resolve-module '(eutopia llm formats)))
         (llm (resolve-module '(eutopia llm)))
         (read-stream (module-ref fmt 'read-stream))
         (assemble-deltas (module-ref fmt 'assemble-deltas))
         (sse (string-append
               "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"pong\"},\"finish_reason\":null}]}\n\n"
               "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":null},\"finish_reason\":\"stop\"}]}\n\n"
               "data: {\"id\":\"c1\",\"object\":\"chat.completion.chunk\",\"model\":\"m\",\"choices\":[],\"usage\":{\"prompt_tokens\":11,\"completion_tokens\":2}}\n\n"
               "data: [DONE]\n\n"))
         (msg (assemble-deltas (read-stream (open-input-string sse)))))
    (equal? (filter-map (module-ref llm 'block-text) ((module-ref llm 'message-content) msg))
            '("pong"))))

;; model.md §Streaming: a streamed tool call arrives in pieces — the first delta carries the
;; call's index, id and the function's name; `function.arguments` is a JSON *string* split
;; across deltas and must be concatenated by index and parsed. Hard-coding the arguments to
;; `'()` (or dropping a delta that carries only more of the string) leaves the loop with a
;; call whose arguments are empty: the terminal tool reads `command` out of the alist and
;; gets `#f`, and the run fails with nothing to say.
(check-that "a streamed tool call's arguments are accumulated by index and parsed"
  (let* ((fmt (resolve-module '(eutopia llm formats)))
         (llm (resolve-module '(eutopia llm)))
         (read-stream (module-ref fmt 'read-stream))
         (assemble-deltas (module-ref fmt 'assemble-deltas))
         (sse (string-append
               "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"id\":\"call_1\",\"type\":\"function\",\"function\":{\"name\":\"terminal\",\"arguments\":\"\"}}]}}]}\n\n"
               "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"function\":{\"arguments\":\"{\\\"command\\\":\\\"ls\\\"\"}}]}}]}\n\n"
               "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"function\":{\"arguments\":\"}\"}}]}}]}\n\n"
               "data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"tool_calls\"}]}\n\n"
               "data: [DONE]\n\n"))
         (msg (assemble-deltas (read-stream (open-input-string sse))))
         (calls (filter-map (module-ref llm 'block-tool-call)
                            ((module-ref llm 'message-content) msg)))
         (call (and (pair? calls) (car calls))))
    (equal? (list (assq-ref call 'id) (assq-ref call 'name) (assq-ref call 'arguments))
            '("call_1" terminal ((command . "ls"))))))

;; A call with no arguments at all stays empty rather than inventing one, and two calls in one
;; stream keep their own ids, names and argument strings.
(check-that "two streamed calls keep their own arguments, and a call with none stays empty"
  (let* ((fmt (resolve-module '(eutopia llm formats)))
         (llm (resolve-module '(eutopia llm)))
         (read-stream (module-ref fmt 'read-stream))
         (assemble-deltas (module-ref fmt 'assemble-deltas))
         (sse (string-append
               "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"id\":\"c1\",\"type\":\"function\",\"function\":{\"name\":\"terminal\",\"arguments\":\"{\\\"command\\\":\\\"ls\\\"\"}}]}}]}\n\n"
               "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"function\":{\"arguments\":\"}\"}}]}}]}\n\n"
               "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":1,\"id\":\"c2\",\"type\":\"function\",\"function\":{\"name\":\"todo\"}}]}}]}\n\n"
               "data: [DONE]\n\n"))
         (msg (assemble-deltas (read-stream (open-input-string sse))))
         (calls (filter-map (module-ref llm 'block-tool-call)
                            ((module-ref llm 'message-content) msg))))
    (equal? (map (lambda (c) (list (assq-ref c 'id) (assq-ref c 'name) (assq-ref c 'arguments)))
                 calls)
            '(("c1" terminal ((command . "ls"))) ("c2" todo ())))))
;; An OpenAI-compatible gateway that re-serialises a stream (aigate does) restarts `index`
;; at 0 for the next tool call and can follow it with an argument delta under an index no
;; call ever opened.  Keying only by index merged the two calls into one, and the trailing
;; delta became a nameless call that string->symbol refused — the whole turn went "failed".
(check-that "a stream whose indices reset still assembles two calls"
  (let* ((fmt (resolve-module '(eutopia llm formats)))
         (llm (resolve-module '(eutopia llm)))
         (read-stream (module-ref fmt 'read-stream))
         (assemble-deltas (module-ref fmt 'assemble-deltas))
         (sse (string-append
               "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"id\":\"c1\",\"type\":\"function\",\"function\":{\"name\":\"terminal\",\"arguments\":\"{\\\"command\\\":\\\"ls\\\"\"}}]}}]}\n\n"
               "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"function\":{\"arguments\":\"}\"}}]}}]}\n\n"
               "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"id\":\"c2\",\"type\":\"function\",\"function\":{\"name\":\"todo\",\"arguments\":\"\"}}]}}]}\n\n"
               "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":1,\"function\":{\"arguments\":\"{}\"}}]}}]}\n\n"
               "data: [DONE]\n\n"))
         (msg (assemble-deltas (read-stream (open-input-string sse))))
         (calls (filter-map (module-ref llm 'block-tool-call)
                            ((module-ref llm 'message-content) msg))))
    (equal? (map (lambda (c) (list (assq-ref c 'id) (assq-ref c 'name) (assq-ref c 'arguments)))
                 calls)
            '(("c1" terminal ((command . "ls"))) ("c2" todo ())))))

;; model.md §One vocabulary: a tool call's arguments are "an association list of argument
;; names to values" (agent-loop's `call-arguments-of`), and every tool reads one with `assq`
;; on a symbol — `(assq 'command arguments)` in the terminal tool. guile-json answers **string**
;; keys, so a reader that hands the parsed object straight through leaves the executor with a
;; call whose every field lookup misses: the terminal tool gets `command` = #f and the run
;; fails with nothing to say. The keys are symbols by the time the loop sees them, on the
;; streaming path and the non-streaming reader alike, and a nested object or array keeps its
;; shape (object → alist, array → list).
(check-that "a tool call's argument keys are symbols on both readers, nested values kept"
  (let* ((fmt (resolve-module '(eutopia llm formats)))
         (llm (resolve-module '(eutopia llm)))
         (read-reply (module-ref fmt 'chat-completion-reply))
         (read-stream (module-ref fmt 'read-stream))
         (assemble-deltas (module-ref fmt 'assemble-deltas))
         (streamed (string-append
                    "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"id\":\"c1\",\"type\":\"function\",\"function\":{\"name\":\"files\",\"arguments\":\"{\\\"path\\\":\\\"/tmp/x\\\",\\\"replacements\\\":[{\\\"old\\\":\\\"a\\\",\\\"new\\\":\\\"b\\\"}]}\"}}]}}]}\n\n"
                    "data: [DONE]\n\n"))
         (non-streamed '((choices . (((message . ((tool_calls . (((id . "c1")
                                                             (function . ((name . "files")
                                                                          (arguments . "{\"path\":\"/tmp/x\",\"replacements\":[{\"old\":\"a\",\"new\":\"b\"}]}")))))))))))))
         (calls-of (lambda (msg)
                     (filter-map (module-ref llm 'block-tool-call)
                                 ((module-ref llm 'message-content) msg))))
         (args-of (lambda (calls) (assq-ref (car calls) 'arguments)))
         (streamed-args (args-of (calls-of (assemble-deltas (read-stream (open-input-string streamed))))))
         (non-streamed-args (args-of (calls-of (read-reply non-streamed)))))
    (and (equal? streamed-args non-streamed-args)
         (equal? (assq 'path streamed-args) (cons 'path "/tmp/x"))
         ;; A nested object's keys are symbols too, and an array is a list of alists.
         (let ((reps (assq 'replacements streamed-args)))
           (and (pair? reps)
                (list? (cdr reps))
                (equal? (assq 'old (car (cdr reps))) (cons 'old "a"))
                (equal? (assq 'new (car (cdr reps))) (cons 'new "b")))))))

;; model.md §Usage: the counts a provider reports are reported, never inferred. The usage chunk
;; is the only place an OpenAI-compatible stream carries them, and it has no choice at all
;; (`"choices": []`). The event carries the counts the wire reported — prompt and completion
;; always, `cache-read` only when a cache count was in the chunk — and a chunk with no usage
;; field says nothing rather than zero.
(check-that "a usage chunk's counts become a usage event, cache-read only when reported"
  (let* ((fmt (resolve-module '(eutopia llm formats)))
         (read-stream (module-ref fmt 'read-stream))
         (delta-event (module-ref fmt 'delta-event))
         (sse (string-append
               "data: {\"choices\":[{\"delta\":{\"content\":\"hi\"}}]}\n\n"
               "data: {\"choices\":[],\"usage\":{\"prompt_tokens\":11,\"completion_tokens\":2,\"prompt_tokens_details\":{\"cached_tokens\":7}}}\n\n"
               "data: {\"choices\":[],\"usage\":{\"prompt_tokens\":5,\"completion_tokens\":1}}\n\n"
               "data: [DONE]\n\n"))
         (events (filter-map delta-event (read-stream (open-input-string sse)))))
    (equal? events
            '((text "hi")
              ((event . usage) (prompt . 11) (completion . 2) (cache-read . 7))
              ((event . usage) (prompt . 5) (completion . 1))))))

;; model.md §Streaming: a stream says why it stopped (a chunk names a `finish_reason`, the
;; wire ends with `[DONE]`). A stream that ends without either was cut mid-generation — an
;; upstream gateway timeout closes the connection — and assembling what arrived so far turns
;; that into an empty or partial reply the loop records as a normal conclusion ("concluded").
;; `stream-finished?` is what tells the two apart: a stream with a finish reason finished,
;; one that stopped at end of input without it did not.
(check-that "a stream that stops without a finish_reason did not finish"
  (let* ((fmt (resolve-module '(eutopia llm formats)))
         (read-stream (module-ref fmt 'read-stream))
         (stream-finished? (module-ref fmt 'stream-finished?))
         (cut (string-append
               "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"par\"},\"finish_reason\":null}]}\n\n"))
         (finished (string-append
                    "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"hi\"},\"finish_reason\":null}]}\n\n"
                    "data: {\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"stop\"}]}\n\n"
                    "data: [DONE]\n\n"))
         (cut-done? (call-with-values
                        (lambda () (read-stream (open-input-string cut)))
                      (lambda (deltas done?) (cons (length deltas) (stream-finished? deltas done?)))))
         (full-done? (call-with-values
                         (lambda () (read-stream (open-input-string finished)))
                       (lambda (deltas done?) (stream-finished? deltas done?)))))
    ;; the cut stream carried a delta and never said it was done; the finished one did
    (and (equal? cut-done? '(1 . #f))
         (eq? full-done? #t))))

;; model.md §The call: the model is shown tool schemas. The harness declares them in its own
;; schema language — `(object (command string))` — and the wire carries JSON Schema. A
;; parameter list sent unchanged is `["object", [["command", ["string"]]]]`, which no model
;; can read: it invents placeholder arguments and every call is refused. Every format's tool
;; builder goes through `parameter-schema`, so all four are checked here against the shape.
(check-that "a tool declaration's parameters reach every wire as JSON Schema"
  (let* ((fmt (resolve-module '(eutopia llm formats)))
         (build (module-ref fmt 'chat-completion-request))
         (to-json (module-ref fmt 'to-json))
         (schema-of (module-ref fmt 'parameter-schema))
         (to-anthropic (module-ref fmt 'tool->anthropic))
         (to-responses (module-ref fmt 'tool->responses))
         (to-google (module-ref fmt 'tool->google))
         (decl (list (cons 'name 'terminal)
                     (cons 'description "Run a shell command.")
                     (cons 'parameters '(object ((command string) (sandbox-mode symbol))))))
         (alist-decl (list (cons 'name 'ask)
                           (cons 'description "Ask.")
                           (cons 'parameters '((question . string) (choices . list)))))
         (request (build (list (cons 'endpoint "https://e.invalid/v1")
                               (cons 'model "m")
                               (cons 'credential "k")
                               (cons 'messages '())
                               (cons 'tools (list decl alist-decl)))))
         (body (cdr (assq 'body request)))
         (wire (to-json body))
         (out (cdr (assoc "tools" wire)))
         (first (vector-ref out 0))
         (fn (cdr (assoc "function" first)))
         (params (cdr (assoc "parameters" fn)))
         (props (cdr (assoc "properties" params)))
         (command (assoc "command" props)))
    (and (equal? (cdr (assoc "type" params)) "object")
         ;; the field's type is a JSON Schema type name, never a list
         (equal? (cdr (assoc "type" (cdr command))) "string")
         (equal? (cdr (assoc "type" (cdr (assoc "sandbox-mode" props)))) "string")
         ;; the alist shape converts the same way; `list` is an array
         (let* ((second (vector-ref out 1))
                (p2 (cdr (assoc "parameters" (cdr (assoc "function" second)))))
                (props2 (cdr (assoc "properties" p2))))
           (and (equal? (cdr (assoc "type" p2)) "object")
                (equal? (cdr (assoc "type" (cdr (assoc "question" props2)))) "string")
                (equal? (cdr (assoc "type" (cdr (assoc "choices" props2)))) "array")))
         ;; the three other formats' builders carry the schema too, not the declaration list.
         ;; `responses` keys its tool by wire name (strings); the other two use symbols.
         (equal? (cdr (assoc "parameters" (to-responses decl)))
                 (schema-of (cdr (assq 'parameters decl))))
         (equal? (cdr (assq 'input_schema (to-anthropic decl)))
                 (schema-of (cdr (assq 'parameters decl))))
         (equal? (cdr (assq 'parameters (to-google decl)))
                 (schema-of (cdr (assq 'parameters decl)))))))

;; The other three shapes carry the same class of field: a text part that is `null` must read
;; as empty rather than reach `string-append` as a symbol.
(check-that "a responses reply whose text part is null reads as empty"
  (let* ((fmt (resolve-module '(eutopia llm formats)))
         (llm (resolve-module '(eutopia llm)))
         (read-reply (module-ref fmt 'responses-reply))
         (msg (read-reply '((output . (((type . "message")
                                        (content . (((type . "output_text") (text . null)))))))))))
    (null? (filter-map (module-ref llm 'block-text) ((module-ref llm 'message-content) msg)))))


;;; ---------------------------------------------------------------------------
;;; ---------------------------------------------------------------------------
;;; assembly.md §Resolution — a row pins by version, tag or commit, and the installed
;;; side answers with evidence. Written against the contract as written: composition
;;; never read `commit`, does not know what a tag is, and no component carries
;;; evidence yet, so each of these fails until the implementation exists.
;;; ---------------------------------------------------------------------------

(check-that "a row pinning a commit is checked against evidence, and one without it says so"
  (let ((outcome (catch #t
                   (lambda ()
                     ((module-ref (resolve-module '(eutopia composition)) 'composition-compose)
                      (list (list 'name "probe") (list 'role 'executor)
                            (cons 'components
                                  (list (list 'component
                                              (list 'id 'llm)
                                              (list 'name 'eutopia-llm)
                                              (list 'commit "1111111111111111111111111111111111111111")))))))
                   (lambda (key . args) key))))
    (eq? outcome 'composition-no-evidence)))

(check-that "a row pinning a tag is checked against evidence, and one without it says so"
  (let ((outcome (catch #t
                   (lambda ()
                     ((module-ref (resolve-module '(eutopia composition)) 'composition-compose)
                      (list (list 'name "probe") (list 'role 'executor)
                            (cons 'components
                                  (list (list 'component
                                              (list 'id 'llm)
                                              (list 'name 'eutopia-llm)
                                              (list 'tag "llm-v0.2.0")))))))
                   (lambda (key . args) key))))
    (eq? outcome 'composition-no-evidence)))

(check-that "when a commit and a version disagree, the commit decides"
  (let ((outcome (catch #t
                   (lambda ()
                     ((module-ref (resolve-module '(eutopia composition)) 'composition-compose)
                      (list (list 'name "probe") (list 'role 'executor)
                            (cons 'components
                                  (list (list 'component
                                              (list 'id 'llm)
                                              (list 'name 'eutopia-llm)
                                              (list 'version "9.9.9")
                                              (list 'commit "1111111111111111111111111111111111111111")))))))
                   (lambda (key . args) key))))
    (not (eq? outcome 'composition-version-mismatch))))

(check-that "a row that cannot be satisfied is a structured requirement, raised before anything starts"
  (let ((outcome (catch #t
                   (lambda ()
                     ((module-ref (resolve-module '(eutopia composition)) 'composition-compose)
                      (list (list 'name "probe") (list 'role 'executor)
                            (cons 'components
                                  (list (list 'component
                                              (list 'id 'nope)
                                              (list 'name 'eutopia-nothing)
                                              (list 'tag "nothing-v0.1.0")))))))
                   (lambda (key . args) key))))
    (eq? outcome 'composition-missing)))

(check-that "a tag name is derived from the component's name, the way a module name is"
  (equal? ((module-ref (resolve-module '(eutopia composition)) 'component-tag-name)
           'eutopia-llm "0.2.0")
          "llm-v0.2.0"))

;;; ---------------------------------------------------------------------------
;;; assembly.md §Resolution — the evidence a build recorded, and the providers asked.
;;;
;;; A package build records, with the component, the commit it came from and the tags
;;; pointing at it. The suite writes the module a build would: one per component on the
;;; load path, named after the component. The component module itself is the real one.
;;; ---------------------------------------------------------------------------

(define evidence-root
  (string-append (or (getenv "TMPDIR") "/tmp") "/eutopia-evidence-"
                 (number->string (getpid))))

(define (write-evidence!)
  (let ((dir (string-append evidence-root "/eutopia/evidence")))
    (system* "mkdir" "-p" dir)
    (call-with-output-file (string-append dir "/eutopia-llm.scm")
      (lambda (port)
        (display "(define-module (eutopia evidence eutopia-llm)\n" port)
        (display "  #:export (component-evidence))\n" port)
        (display "(define component-evidence\n" port)
        (display "  '((module (eutopia llm))\n" port)
        (display "    (commit \"1111111111111111111111111111111111111111\")\n" port)
        (display "    (tags (\"llm-v0.2.0\"))))\n" port)))
    (add-to-load-path evidence-root)))

(define (compose-one pin)
  "The outcome of composing one llm row pinned by PIN: rows, or the key raised."
  (catch #t
    (lambda ()
      ((module-ref (resolve-module '(eutopia composition)) 'composition-compose)
       (list (list 'name "probe") (list 'role 'executor)
             (cons 'components
                   (list (list 'component (list 'id 'llm)
                               (list 'name 'eutopia-llm) pin))))))
    (lambda (key . args) key)))

(check-that "a commit row the evidence records composes"
  (begin (write-evidence!)
         (pair? (compose-one (list 'commit "1111111111111111111111111111111111111111")))))

(check-that "a commit the evidence does not record is a mismatch"
  (eq? (compose-one (list 'commit "2222222222222222222222222222222222222222"))
       'composition-commit-mismatch))

(check-that "a tag the evidence records composes"
  (pair? (compose-one (list 'tag "llm-v0.2.0"))))

;; assembly.md §Resolution: "A tag that has moved since the build is a mismatch, and the
;; row says so." The evidence holds the tags that pointed at the commit at the build; a
;; tag that names something else now is not among them.
(check-that "a tag that has moved since the build is a mismatch"
  (eq? (compose-one (list 'tag "llm-v0.0.1")) 'composition-tag-mismatch))

;; assembly.md §Resolution: "a provider that cannot supply it answers with what was asked
;; for and from where". Each provider asked says the component's name, the pin it was
;; asked for, and its own name.
(check-that "a provider that cannot supply a row answers with what was asked and from where"
  (let ((payload (catch 'composition-missing
                   (lambda ()
                     ((module-ref (resolve-module '(eutopia composition)) 'composition-compose)
                      (list (list 'name "probe") (list 'role 'executor)
                            (cons 'components
                                  (list (list 'component (list 'id 'nope)
                                              (list 'name 'eutopia-nothing)
                                              (list 'version "0.1.0")))))))
                   (lambda (key . args) (car args)))))
    (define (value-of answer key)
      (let ((p (assq key answer))) (and p (cadr p))))
    (and (list? payload)
         (= 2 (length payload))
         (equal? (map (lambda (a) (value-of a 'from)) payload) '(channel directory))
         (every (lambda (answer)
                  (and (eq? (value-of answer 'name) 'eutopia-nothing)
                       (equal? (value-of answer 'asked) '(version "0.1.0"))))
                payload))))

;;; assembly.md §Resolution: "The distribution says where the code lives." A component whose
;;; module name does not follow the rule resolves through the distribution's statement.
(check-that "a component whose module is named differently resolves through the distribution"
  (let ((rows ((module-ref (resolve-module '(eutopia composition)) 'composition-compose)
               (list (list 'name "probe") (list 'role 'executor)
                     (cons 'components
                           (list (list 'component (list 'id 'sandbox)
                                       (list 'name 'eutopia-sandbox)
                                       (list 'version "0.2.0"))))))))
    (and (pair? rows)
         (equal? ((module-ref (resolve-module '(eutopia composition)) 'composition-row-module)
                  (car rows))
                 '(eutopia confinement)))))

;;; program.md §Where a deployment's data lives: the deployment's home is named by its
;;; instance name, under the platform's data directory, and two environment variables
;;; override the default.
(check-that "eutopia-home names the deployment's directory by its instance name"
  (let ((h (eutopia-home "probe")))
    (and (string? h) (string-contains h "eutopia/probe") #t)))

(check-that "EUTOPIA_HOME overrides the whole deployment directory"
  (let ((before (getenv "EUTOPIA_HOME")))
    (setenv "EUTOPIA_HOME" "/tmp/eutopia-home-probe")
    (let ((h (eutopia-home "probe")))
      (if before (setenv "EUTOPIA_HOME" before) (unsetenv "EUTOPIA_HOME"))
      (and (equal? h "/tmp/eutopia-home-probe") #t))))

(check-that "eutopia-agents-home is ~/.agents unless overridden"
  (let ((before (getenv "EUTOPIA_AGENTS_HOME")))
    (unsetenv "EUTOPIA_AGENTS_HOME")
    (let ((a (eutopia-agents-home)))
      (if before (setenv "EUTOPIA_AGENTS_HOME" before) #t)
      (and (string-suffix? "/.agents" a) #t))))


;;; ---------------------------------------------------------------------------
;;; Input modes (input-modes.md)
;;; ---------------------------------------------------------------------------
;;;
;;; Ownership answers "who may write"; a mode answers "what happens when they do":
;;; queue makes a message a turn of its own after the current one, steer joins the running
;;; turn at its next step boundary, interrupt ends the turn and keeps what was queued,
;;; inject adds context without starting a turn.

(define (input-loop-mod)
  (resolve-module '(eutopia agent-loop)))

(define (input-provider mod)
  "A provider that answers with one text block, through the llm module."
  (let ((llm (resolve-module '(eutopia llm))))
    (lambda (request)
      ((module-ref llm 'llm-message)
       (list 'role 'assistant)
       (list 'content (list ((module-ref llm 'text-block) "fine")))))))

(define (submit! mod agent mode text)
  ((module-ref mod 'agent-loop-submit!) agent mode text))

(check-that "a queued message becomes a turn of its own after the current one"
  (if (need "eutopia-agent-loop" '(eutopia agent-loop) '(agent-loop-submit! agent-loop-take!))
      (let* ((mod (input-loop-mod))
             (configure! (module-ref mod 'agent-loop-configure!))
             (start (module-ref mod 'agent-loop-start))
             (run (module-ref mod 'agent-loop-run))
             (inbox (module-ref mod 'agent-loop-inbox))
             (record (loop-record))
             (agent (loop-agent record)))
        (configure! (list 'provider (input-provider mod)))
        (start agent (list 'task "first"))
        (submit! mod agent 'queue "second")
        (let ((before (inbox agent)))
          (and (= 1 (length before))
               (eq? (car (car before)) 'queue)
               (equal? (run agent (list 'task "first")) '(concluded "fine"))
               (eq? (inbox agent) '())
               #t)))
      #f))

(check-that "a steer message is taken by the turn that is running"
  (if (need "eutopia-agent-loop" '(eutopia agent-loop) '(agent-loop-submit! agent-loop-drain!))
      (let* ((mod (input-loop-mod))
             (configure! (module-ref mod 'agent-loop-configure!))
             (start (module-ref mod 'agent-loop-start))
             (step (module-ref mod 'agent-loop-step))
             (inbox (module-ref mod 'agent-loop-inbox))
             (record (loop-record))
             (agent (loop-agent record))
             (session (resolve-module '(eutopia session))))
        (configure! (list 'provider (input-provider mod)))
        (start agent (list 'task "grow"))
        (submit! mod agent 'steer "change of plan")
        (step agent)
        (let ((kinds (map (module-ref session 'entry-kind-of)
                          ((module-ref session 'session-entries) record))))
          (and (eq? (inbox agent) '())
               (memq 'input kinds)
               #t)))
      #f))

;; `inject` was a fourth mode that no plan named, no caller submitted, and no projection
;; distinguished from `steer`: the loop took it at the same step boundary, wrote it as the same
;; `input` entry, and handed it to the model the same way. It is removed rather than kept as a
;; name for the same behaviour, and a caller that still names it is refused like any other
;; unknown mode (input-modes.md §Whether a turn is running decides what is available).
(check-that "inject is refused like any mode the loop does not implement"
  (if (need "eutopia-agent-loop" '(eutopia agent-loop) '(agent-loop-submit! agent-loop-inbox))
      (let* ((mod (input-loop-mod))
             (configure! (module-ref mod 'agent-loop-configure!))
             (start (module-ref mod 'agent-loop-start))
             (inbox (module-ref mod 'agent-loop-inbox))
             (submit! (module-ref mod 'agent-loop-submit!))
             (record (loop-record))
             (agent (loop-agent record)))
        (configure! (list 'provider (input-provider mod)))
        (start agent (list 'task "grow"))
        (catch #t
          (lambda ()
            (submit! mod agent 'inject "note for the step")
            ;; a refusal is an error, not an accepted message sitting in the inbox
            #f)
          (lambda (key . args)
            (and (eq? (inbox agent) '())))))
      #f))

(check-that "interrupt ends the turn, keeps what was queued, and carries its own message"
  (if (need "eutopia-agent-loop" '(eutopia agent-loop) '(agent-loop-submit! agent-loop-stop))
      (let* ((mod (input-loop-mod))
             (configure! (module-ref mod 'agent-loop-configure!))
             (start (module-ref mod 'agent-loop-start))
             (inbox (module-ref mod 'agent-loop-inbox))
             (record (loop-record))
             (agent (loop-agent record)))
        (configure! (list 'provider (input-provider mod)))
        (start agent (list 'task "grow"))
        (submit! mod agent 'queue "waiting")
        (let ((outcome (submit! mod agent 'interrupt "do this instead")))
          (and (equal? outcome '(interrupted))
               ;; the run is stopped: the next step answers done cancelled
               (equal? ((module-ref mod 'agent-loop-step) agent) '(done cancelled))
               ;; What was queued is still queued, and the interrupting message waits with
               ;; it as the message that follows the stop (input-modes.md §The three
               ;; behaviours, in order): the interrupt itself is not queued, its message is.
               (= 2 (length (inbox agent)))
               (member (cons 'queue "do this instead") (inbox agent))
               #t)))
      #f))

;; input-modes.md §The three behaviours, in order: the interrupting message "waits in the
;; inbox, and the turn that was stopped sends it when it reports `done`". The provider here
;; interrupts from inside the model call — that is another writer acting while the turn runs,
;; which is the state the mode exists for — and it interrupts once, because a provider that
;; interrupted every call would interrupt the message it had just sent. The message was sent
;; only if the loop walked a second turn for it, which is what a second model call proves.
;;
;; The identity is fresh: `*runs*` and the inbox are module state keyed by id, and the id an
;; earlier check used still holds whatever that check left behind — a message left by an
;; earlier assertion would be taken here and read as a message this one carried.
(check-that "the message an interrupt carries is sent by the turn that was stopped"
  (if (need "eutopia-agent-loop" '(eutopia agent-loop)
            '(agent-loop-configure! agent-loop-submit! agent-loop-inbox agent-loop-run))
      (let* ((mod (input-loop-mod))
             (configure! (module-ref mod 'agent-loop-configure!))
             (run (module-ref mod 'agent-loop-run))
             (inbox (module-ref mod 'agent-loop-inbox))
             (llm (resolve-module '(eutopia llm)))
             (record (loop-record))
             (agent (list 'agent (list 'id 'fresh-interrupt-carried) (list 'session record)))
             (calls 0))
        (configure!
         (list 'provider
               (lambda (request)
                 (set! calls (+ calls 1))
                 (when (= calls 1)
                   (submit! mod agent 'interrupt "do this instead"))
                 ((module-ref llm 'llm-message)
                  (list 'role 'assistant)
                  (list 'content (list ((module-ref llm 'text-block) "fine")))))))
        (run agent (list 'task "grow"))
        (and ;; the carried message was taken, so nothing waits for a later start
             (eq? (inbox agent) '())
             ;; one call for the task, one for the message that followed the stop
             (= 2 calls)
             #t))
      #f))

;; protocol.md §Queue: the queue is the loop's state read as it stands, and the mode travels
;; with the text — a surface that shows what is waiting learns from the pair not only what is
;; waiting but what happens when it is taken. The order is arrival order, oldest first.
(check-that "the inbox answers what is waiting, with each mode, oldest first"
  (if (need "eutopia-agent-loop" '(eutopia agent-loop) '(agent-loop-submit! agent-loop-inbox))
      (let* ((mod (input-loop-mod))
             (configure! (module-ref mod 'agent-loop-configure!))
             (start (module-ref mod 'agent-loop-start))
             (inbox (module-ref mod 'agent-loop-inbox))
             (record (loop-record))
             (agent (loop-agent record)))
        (configure! (list 'provider (input-provider mod)))
        (start agent (list 'task "grow"))
        ;; The inbox is the loop's state and is not cleared by starting a run: a message
        ;; submitted before the run is still waiting. This assertion therefore reads what is
        ;; waiting now rather than assuming an empty start.
        (let ((before (length (inbox agent))))
          (submit! mod agent 'queue "second thing")
          (submit! mod agent 'steer "change of plan")
          (let ((waiting (inbox agent)))
            (and (= (+ before 2) (length waiting))
                 (equal? (list-ref waiting before) '(queue . "second thing"))
                 (equal? (list-ref waiting (+ before 1)) '(steer . "change of plan"))))))
      #f))

;; input-modes.md §Whether a turn is running decides what is available: the modes presuppose a
;; turn — `steer` and `interrupt` need one to steer or interrupt, `queue` needs one to follow.
;; With no turn running, none of them is available, and a message is sent the ordinary way.
(check-that "no mode is available when no turn is running"
  (if (need "eutopia-agent-loop" '(eutopia agent-loop) '(agent-loop-submit! agent-loop-inbox))
      (let* ((mod (input-loop-mod))
             (inbox (module-ref mod 'agent-loop-inbox))
             (record (loop-record))
             (agent (loop-agent record)))
        ;; no `start`: the agent has never run, so there is no turn to steer, interrupt or
        ;; follow, and every mode must be refused rather than silently queued. The identity is
        ;; fresh because `*runs*` is module state and an id used by an earlier check would
        ;; still be running here.
        (let ((agent (list 'agent (list 'id 'fresh-idle) (list 'session record))))
          (let ((refused (lambda (mode)
                           (catch #t
                             (lambda () (submit! mod agent mode "text") #f)
                             (lambda (key . args) #t)))))
            (and (refused 'steer)
                 (refused 'interrupt)
                 (refused 'queue)
                 (eq? (inbox agent) '())))))
      #f))

;; input-modes.md §The inbox: an inbox belongs to the agent, not to one run, so a message the
;; turn it was submitted for never took is still there when the next turn starts — and the next
;; start pays that debt before anything new.
(check-that "a message left when a run ends is sent when the run is next started"
  (if (need "eutopia-agent-loop" '(eutopia agent-loop)
            '(agent-loop-submit! agent-loop-inbox agent-loop-take!))
      (let* ((mod (input-loop-mod))
             (configure! (module-ref mod 'agent-loop-configure!))
             (start (module-ref mod 'agent-loop-start))
             (stop (module-ref mod 'agent-loop-stop))
             (inbox (module-ref mod 'agent-loop-inbox))
             (take! (module-ref mod 'agent-loop-take!))
             (record (loop-record)))
        (configure! (list 'provider (input-provider mod)))
        ;; a fresh identity: `*runs*` is keyed by id, and an id an earlier check left running
        ;; would not be the ended run this check is about.
        (let ((agent (list 'agent (list 'id 'fresh-leftover) (list 'session record))))
          (start agent (list 'task "first"))
          (stop agent)
          ;; the run is over; a message submitted now belongs to the agent, not to that run
          (submit! mod agent 'steer "guide the next one")
          (and (not (eq? (inbox agent) '()))
               ;; the next start still owes it: it is taken, not discarded
               (equal? (take! agent 'steer) "guide the next one")
               (eq? (inbox agent) '()))))
      #f))

;; input-modes.md §The inbox: the loop drains in arrival order, one message at a time, and each
;; taken message may start a turn of its own. Four messages and no start is four turns.
(check-that "the inbox drains in arrival order, one message at a time"
  (if (need "eutopia-agent-loop" '(eutopia agent-loop) '(agent-loop-submit! agent-loop-inbox))
      (let* ((mod (input-loop-mod))
             (configure! (module-ref mod 'agent-loop-configure!))
             (start (module-ref mod 'agent-loop-start))
             (inbox (module-ref mod 'agent-loop-inbox))
             (record (loop-record))
             (agent (loop-agent record)))
        (configure! (list 'provider (input-provider mod)))
        ;; a mode needs a running turn, so the run exists before anything can be submitted.
        ;; The identity is fresh because `*runs*` and `*inboxes*` are module state keyed by id:
        ;; an id an earlier check used would already be running, or would carry its inbox.
        (let ((agent (list 'agent (list 'id 'fresh-order) (list 'session record))))
          (start agent (list 'task "grow"))
          (submit! mod agent 'steer "A1")
          (submit! mod agent 'steer "A2")
          (submit! mod agent 'queue "B1")
          (submit! mod agent 'queue "B2")
          (equal? (inbox agent)
                  '((steer . "A1") (steer . "A2") (queue . "B1") (queue . "B2")))))
      #f))

(check-that "a mode that is not one of the three is refused"
  (if (need "eutopia-agent-loop" '(eutopia agent-loop) '(agent-loop-submit!))
      (let* ((mod (input-loop-mod))
             (configure! (module-ref mod 'agent-loop-configure!))
             (start (module-ref mod 'agent-loop-start))
             (record (loop-record))
             (agent (loop-agent record)))
        (configure! (list 'provider (input-provider mod)))
        (start agent (list 'task "x"))
        (catch #t
          (lambda () (submit! mod agent 'urgent "x") #f)
          (lambda (key . args) #t)))
      #f))

;; transcript.md §Record entries — a todo entry: "A `todo` entry carries the whole list, and
;; the newest one is the list." protocol.md §Updates: a `todo` update carries `items`, the
;; whole list, and an item names its own status or names none.
(check-that "a todo entry projects to one update carrying the whole list"
  (if (need "eutopia-history-projection" '(eutopia history-projection)
          '(visible-entry? entry->update))
      (let* ((make-entry (module-ref (resolve-module '(eutopia session)) 'session-entry))
             (visible? (module-ref (resolve-module '(eutopia history-projection)) 'visible-entry?))
             (update (module-ref (resolve-module '(eutopia history-projection)) 'entry->update))
             (entry (make-entry (kind 'todo)
                                (content (list (cons 'todo (list 'list
                                                                 (list (cons 'id 'a) (cons 'status 'completed))
                                                                 (list (cons 'id 'b))))))))
             (u (update 7 entry)))
        (and (visible? entry)
             (equal? (assq-ref u 'kind) "todo")
             (equal? (assq-ref u 'seq) 7)
             ;; the list is the entry's items, whole: no delta, no status added to the item
             ;; that named none. The items are a vector so the wire writes repeated elements
             ;; under `items` (an update's field is a named element, and a list would be one
             ;; alist).
             (let ((items (assq-ref u 'items)))
               (and (vector? items)
                    (equal? (vector->list items)
                            (list (list (cons 'id 'a) (cons 'status 'completed))
                                  (list (cons 'id 'b))))))))
      #f))

;; session.md §Record entries: a todo tool writes its snapshot straight to the record
;; ("A todo write appends a snapshot to the calling agent's session"), so an observer attached
;; only to the loop's own append path would never see it. protocol.md §Updates: the surface
;; shows what the stream carried, so the snapshot has to reach the stream.
(check-that "an entry a tool appends is observed, not only the loop's own"
  (if (need "eutopia-session" '(eutopia session) '(session-open session-append session-entry
                                                     current-append-observer))
      (let* ((open* (module-ref (resolve-module '(eutopia session)) 'session-open))
             (append* (module-ref (resolve-module '(eutopia session)) 'session-append))
             (build (module-ref (resolve-module '(eutopia session)) 'session-entry))
             (observer (module-ref (resolve-module '(eutopia session)) 'current-append-observer))
             (kind-of (module-ref (resolve-module '(eutopia session)) 'entry-kind-of))
             (record (open* (list 'id "t") (list 'producer 'user)))
             (seen '()))
        ;; A tool holds no reference to the loop: it appends through `session-append` only.
        (parameterize ((observer (lambda (e) (set! seen (cons (kind-of e) seen)))))
          (append* record (build (list 'kind 'todo)
                                 (list 'content (list (cons 'todo (list 'list)))))))
        (equal? seen '(todo)))
      #f))

;; session.md §Record entries: the record keeps what it counted, and the projection is a view
;; of it. transcript.md §The projection passes over what a surface does not show: usage is
;; bookkeeping, written for the record and never sent to a model. So an `usage` entry has no
;; surface item — not an empty one, and not a bubble saying what the provider counted.
(check-that "an entry the surface passes over projects to no item, not to a message"
  (if (need "eutopia-history-projection" '(eutopia history-projection)
          '(visible-entry? entry->update))
      (let* ((make-entry (module-ref (resolve-module '(eutopia session)) 'session-entry))
             (visible? (module-ref (resolve-module '(eutopia history-projection)) 'visible-entry?))
             (update (module-ref (resolve-module '(eutopia history-projection)) 'entry->update))
             (usage (make-entry (kind 'usage)
                                (content (list (cons 'prompt 1200) (cons 'completion 340)))
                                (producer 'provider)))
             (compact (make-entry (kind 'compact)
                                  (content (list (cons 'replaced 4)))))
             (owned (make-entry (kind 'plugin:goals/status)
                                (content (list (cons 'state 'running))))))
        (and (not (visible? usage))
             (not (visible? compact))
             (not (visible? owned))
             (not (update 3 usage))
             (not (update 4 compact))
             (not (update 5 owned))))
      #f))

;; instance.md §Top-level structure: every example in the reference is a document the
;; loader reads. The document and the implementation disagreed once — the example nested
;; the deployment's fields under `instance` while the tables put them at the top level —
;; and no assertion caught it, because the suite built its documents in code rather than
;; running the example. This one runs the document.
(define (doc-ipsitas-blocks path)
  "The ```scheme blocks in PATH, each as a list of lines."
  (let ((lines (call-with-input-file path
                 (lambda (port)
                   (let loop ((acc '()))
                     (let ((line (read-line port)))
                       (if (eof-object? line) (reverse acc) (loop (cons line acc)))))))))
    (let loop ((rest lines) (in-block #f) (current '()) (blocks '()))
      (cond
       ((null? rest)
        (reverse (if (pair? current) (cons (reverse current) blocks) blocks)))
       ((and (not in-block) (string-prefix? "```scheme" (string-trim (car rest))))
        (loop (cdr rest) #t '() blocks))
       ((and in-block (string-prefix? "```" (string-trim (car rest))))
        (loop (cdr rest) #f '() (cons (reverse current) blocks)))
       (in-block
        (loop (cdr rest) #t (cons (car rest) current) blocks))
       (else (loop (cdr rest) #f current blocks))))))

(define (read-form-from-lines lines)
  "The first datum in LINES, read with the ordinary reader."
  (call-with-input-string (string-join lines "\n") read))

(check-that "every ipsitas example in instance.md is a document the loader reads"
  (let* ((blocks (doc-ipsitas-blocks "docs/reference/instance.md"))
         (documents (filter (lambda (form)
                              (and (pair? form) (eq? (car form) 'ipsitas)))
                            (map (lambda (block)
                                   (catch #t
                                     (lambda () (read-form-from-lines block))
                                     (lambda (key . args) #f)))
                                 blocks)))
         (normalise (module-ref (resolve-module '(eutopia loader)) 'loader-normalise)))
    (and (pair? documents)
         ;; each example reads as an ipsitas and keeps its own name at the top level
         (every (lambda (doc)
                  (let ((fields (normalise doc)))
                    (and (pair? fields)
                         (pair? (assq 'name fields))
                         (pair? (assq 'role fields)))))
                documents)
         #t)))

(format #t "~%passed: ~a  failed: ~a~%" passed failed)
(exit (if (zero? failed) 0 1))
