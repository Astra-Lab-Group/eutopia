;;; eutopia-composition — a document becomes rows, and no module is opened.
;;;
;;; Written from docs/reference/assembly.md §Composition and §Resolution. Composition is a
;;; function: the same document yields the same rows, and applying it again opens nothing.
;;;
;;; The four steps are one rewrite of the same value — rows in, rows out:
;;;
;;;   expand   a profile's bundles, in the order the profile lists them
;;;   apply    the document's patch, once, over the fully expanded set
;;;   resolve  each row's name to the module that provides it
;;;   check    every declared dependency has a provider, and every name resolves once
;;;
;;; A failure at any step is a construction failure: the instance either has every component
;;; it names or it does not run.

(define-module (eutopia composition)
  #:use-module (eutopia service)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (ice-9 ftw)
  #:use-module (eutopia cordis)
  #:use-module (eutopia loader)
  #:export (component-provides component-version component-tag-name
            composition-effect-body composition-service
            composition-compose
            composition-row-id composition-row-name composition-row-version
            composition-row-module composition-row-inject composition-row-config
            composition-rows-of
            profile-form-of profile-servers-of profile-bundles-of profile-added-rows
            composition-servers-of))

;; ---------------------------------------------------------------------------
;; A row
;; ---------------------------------------------------------------------------

;; A row is a component row after composition: the fields the document wrote, plus the
;; module the name resolved to. It stays data; nothing here holds a module handle.
(define (row-field row key)
  (let ((p (assq key (cdr row))))
    (and p (cadr p))))

(define (composition-row-id row) (row-field row 'id))
(define (composition-row-name row) (row-field row 'name))
(define (composition-row-version row) (row-field row 'version))
(define (composition-row-tag row) (row-field row 'tag))
(define (composition-row-module row) (row-field row 'module))
(define (composition-row-inject row)
  (let ((p (assq 'inject (cdr row))))
    (if p (cdr p) '())))

(define (composition-row-config row)
  (let ((p (assq 'config (cdr row))))
    (if p (cadr p) '())))

(define (composition-rows-of doc)
  "The row list a composed document carries. Composition returns rows; this reads them back
   when a caller has a document value in hand."
  (if (and (pair? doc) (eq? (car doc) 'composed))
      (cdr doc)
      doc))

;; ---------------------------------------------------------------------------
;; Step 1 — expand
;; ---------------------------------------------------------------------------

;; assembly.md §Bundles and profiles are modules: a profile is a module that exports one
;; value, `profile` — a form of clauses. A bundle is a module that exports its rows.
;; Both are resolved by the same rule as a component, so there is one search path, not two.

(define (profile-form-of name)
  "The form PROFILE is: a list of clauses, or a construction failure."
  (let* ((module-name (list 'eutopia 'profile name))
         (iface (catch #t
                  (lambda () (resolve-interface module-name))
                  (lambda (key . args) #f))))
    (unless iface
      (throw 'composition-no-profile
             (format #f "no profile named ~a (looked for ~a)" name module-name)))
    (let ((v (module-variable iface 'profile)))
      (unless v
        (throw 'composition-no-profile
               (format #f "the profile ~a exports no profile" name)))
      (variable-ref v))))

;; A profile's form is a list of clauses, each a list whose head is the clause:
;;
;;   (bundle NAME)                  a bundle whose rows this profile stacks, in order
;;   (component (id ...) ...)       a row this profile adds, or replaces by id, with config
;;   (serve NAME)                   a resident server this profile starts (acp, direct, web)
;;
;; A profile is layered: `standard` is the bare form, `acp` adds what makes it reachable
;; over ACP, `web` what makes it reachable by an interface. Later clauses win where ids or
;; server names collide.
(define (profile-clauses-of form clause)
  "The clauses of a profile form whose head is CLAUSE."
  (filter (lambda (c) (and (pair? c) (eq? (car c) clause))) form))

(define (profile-bundles-of name)
  "The bundle names the profile form names, in the order it names them."
  (map cadr (profile-clauses-of (profile-form-of name) 'bundle)))

(define (profile-added-rows name)
  "The rows a profile adds: its `(component ...)` clauses, each already a row."
  (profile-clauses-of (profile-form-of name) 'component))

(define (profile-servers-of name)
  "The resident servers a profile starts, its `(serve NAME)` clauses."
  (map cadr (profile-clauses-of (profile-form-of name) 'serve)))

(define (bundle-rows-of name)
  "The rows BUNDLE exports, or a construction failure."
  (let* ((module-name (list 'eutopia 'bundle name))
         (iface (catch #t
                  (lambda () (resolve-interface module-name))
                  (lambda (key . args) #f))))
    (unless iface
      (throw 'composition-no-bundle
             (format #f "no bundle named ~a (looked for ~a)" name module-name)))
    (let ((v (module-variable iface 'bundle-rows)))
      (unless v
        (throw 'composition-no-bundle
               (format #f "the bundle ~a exports no bundle-rows" name)))
      (variable-ref v))))

(define (document-field doc key)
  "The values a field carries. `(components (component ...) ...)` carries a list, so the
   whole tail is what a caller wants."
  (let ((p (assq key doc)))
    (and p (cdr p))))

(define (document-value doc key)
  "The single value a field carries. `(profile acp)` carries the symbol `acp`, not a list
   of one: a field that takes one value is written as one value, and wrapping it would make
   the name arrive as `(acp)` and resolve a profile called `acp` from a list."
  (let ((v (document-field doc key)))
    (and (pair? v) (null? (cdr v)) (car v))))

(define (document-rows doc)
  "The rows the document itself writes, under `components`."
  (let ((comps (document-field doc 'components)))
    (if comps
        (filter (lambda (x) (and (pair? x) (eq? (car x) 'component))) comps)
        '())))

(define (expand doc)
  "The rows the document's profile or components produce, in order."
  (let ((profile (document-value doc 'profile))
        (direct (document-rows doc)))
    ;; instance.md §Top-level structure: "A missing `instance` or `components` is a
    ;; construction error." A document that names no ipsitas describes no deployment, and
    ;; composing it would assemble an instance nobody asked for.
    (unless (document-field doc 'instance)
      (throw 'composition-no-instance
             "a document names no `instance`"))
    ;; assembly.md §Composition: "components and profile are alternatives", and writing both
    ;; describes the same thing twice.
    (when (and profile (pair? direct))
      (throw 'composition-alternatives
             "a document writes both `profile` and `components`"))
    (when (and (not profile) (null? direct))
      (throw 'composition-no-components
             "a document assembles nothing"))
    (cond
     (profile
      ;; A later bundle's row with an id already present replaces the earlier one: the last
      ;; writer wins, and the order is the document's. A profile's own `(component ...)`
      ;; clauses come after its bundles, so they add or replace rows on top of them.
      (let ((stacked
             (fold (lambda (bundle-name acc)
                     (fold (lambda (row acc)
                             (let ((id (row-field row 'id)))
                               (cons row (remove (lambda (r) (eq? (row-field r 'id) id)) acc))))
                           acc
                           (bundle-rows-of bundle-name)))
                   '()
                   (reverse (profile-bundles-of profile)))))
        (fold (lambda (entry acc)
                (let ((id (row-field entry 'id)))
                  (cons entry (remove (lambda (r) (eq? (row-field r 'id) id)) acc))))
              stacked
              (reverse (profile-added-rows profile)))))
     ((pair? direct) direct)
     (else (throw 'composition-empty "a document names neither a profile nor components")))))

;; ---------------------------------------------------------------------------
;; Step 2 — apply the patch
;; ---------------------------------------------------------------------------

(define (apply-patch rows doc)
  "The rows with the document's patch applied once, over the fully expanded set."
  (let ((patch (document-field doc 'patch)))
    (if (not patch)
        rows
        (fold (lambda (entry acc)
                (let* ((id (row-field entry 'id))
                       (existing (find (lambda (r) (eq? (row-field r 'id) id)) acc)))
                  (cond
                   ;; A field of an existing row is replaced; the rest of the row stays.
                   (existing
                    (cons (merge-row existing entry)
                          (remove (lambda (r) (eq? (row-field r 'id) id)) acc)))
                   ;; A new id is a new row.
                   (else (cons entry acc)))))
              rows
              (filter (lambda (x) (and (pair? x) (eq? (car x) 'component))) patch)))))

(define (merge-row base patch)
  "BASE with PATCH's fields replacing its own, field by field. The id stays BASE's."
  (let* ((base-fields (cdr base))
         (patch-fields (cdr patch))
         (keys (delete-duplicates (append (map car patch-fields) (map car base-fields)))))
    (cons 'component
          (map (lambda (k)
                 (let ((p (assq k patch-fields)))
                   (if p p (assq k base-fields))))
               keys))))

;; ---------------------------------------------------------------------------
;; Step 3 — resolve
;; ---------------------------------------------------------------------------

;; assembly.md §Resolution: "A component names the module that provides it, and the module
;; confirms it." The candidate is derived from the name — `eutopia-token-meter` is
;; `(eutopia token-meter)` — and then the module is asked what it provides. When the two
;; disagree, as `eutopia-sandbox` and `(eutopia confinement)` do, the module that says so is
;; found through the declarations the load path already has loaded, not by opening every
;; module on it.
(define (module-name-for name)
  "The module name a component name suggests, by Guile's own naming rule."
  (let* ((s (symbol->string name))
         (parts (string-split s #\-)))
    (if (and (pair? parts) (string=? (car parts) "eutopia"))
        (let ((rest (cdr parts)))
          (if (null? rest)
              '(eutopia)
              (list 'eutopia (string->symbol (string-join rest "-")))))
        (list (string->symbol s)))))

(define (component-tag-name name version)
  "The tag NAME's VERSION carries, derived the way a module name is:
`eutopia-llm` at 0.2.0 is `llm-v0.2.0` — drop `eutopia-`, append `-v` and the version."
  (let* ((module-name (module-name-for name))
         (rest (if (and (pair? module-name) (eq? (car module-name) 'eutopia))
                   (cdr module-name)
                   (list (string->symbol (symbol->string name))))))
    (string-append (string-join (map symbol->string rest) "-") "-v" version)))

(define (declares? module-name name)
  "Whether MODULE-NAME declares it provides NAME."
  (catch #t
    (lambda ()
      (let ((iface (resolve-interface module-name)))
        (let ((v (module-variable iface 'component-provides)))
          (and v (variable-bound? v)
               (let ((names ((variable-ref v))))
                 (and (list? names) (memq name names) #t))))))
    (lambda (key . args) #f)))

;; assembly.md §Resolution: "Resolution is by name, not by path... where its source lives is a
;; question for the distribution channel." A development tree answers for itself through its
;; distribution module; an installed package answers through the evidence its build recorded.
;; Both are data: the answer does not depend on which modules happen to have been loaded.
(define (distribution-module name)
  "The module this tree's distribution names for component NAME, or #f."
  (catch #t
    (lambda ()
      (let* ((iface (resolve-interface '(eutopia distribution)))
             (v (module-variable iface 'component-modules)))
        (and v (variable-bound? v)
             (let ((p (assq name (variable-ref v))))
               (and p (cdr p))))))
    (lambda (key . args) #f)))

(define (module-for-name name)
  "The module that provides component NAME, or #f when none does.

   The distribution's statement wins; then the naming rule, with the module confirming it
   provides the name."
  (let* ((suggested (module-name-for name))
         (declared (distribution-module name)))
    (cond
     ((and declared (declares? declared name)) declared)
     ((declares? suggested name) suggested)
     (else #f))))

;; ---------------------------------------------------------------------------
;; Evidence
;; ---------------------------------------------------------------------------

;; assembly.md §Resolution: "evidence recorded with the package when it was built — the
;; commit it came from, and the tags that point at it." The build writes one evidence
;; module per component it ships, named after the component: `(eutopia evidence
;; eutopia-llm)` carries `component-evidence`. That name is derived, the way a module name
;; is, so no lookup table stands between a component and what its package recorded.

(define (field-of alist key)
  "KEY's value in the two-element-list ALIST, or #f."
  (let ((p (and (list? alist) (assq key (filter pair? alist)))))
    (and p (cadr p))))

(define (evidence-of name)
  "The evidence recorded for component NAME, or #f when nothing recorded one."
  (catch #t
    (lambda ()
      (let* ((iface (resolve-interface (list 'eutopia 'evidence name)))
             (v (module-variable iface 'component-evidence)))
        (and v (variable-bound? v) (variable-ref v))))
    (lambda (key . args) #f)))

;; ---------------------------------------------------------------------------
;; Resolution providers
;; ---------------------------------------------------------------------------

;; assembly.md §Resolution: "Resolution asks a provider for what the row names; a provider
;; that cannot supply it answers with what was asked for and from where." A provider is a
;; name and a procedure of one row that answers either
;;
;;   (resolved ((module <module-name>) (evidence <evidence-or-#f>)))
;;   (missing ((name <name>) (asked (<pin-name> <pin-value>)) (from <provider-name>)))
;;
;; The channel answers from the evidence its build recorded with the package; the
;; directory answers from the modules a developer has on the load path, and has no
;; evidence to offer. Composition asks them in order; a row no provider supplies is a
;; structured requirement naming what was asked and from where.

(define (provider name resolve)
  (list (cons 'name name) (cons 'resolve resolve)))

(define (provider-resolve p) (cdr (assq 'resolve p)))

(define (row-pin row)
  "What ROW asks for, strongest first: commit, then tag, then version — a two-element
   list, or #f when the row writes none."
  (cond
   ((row-field row 'commit) (list 'commit (row-field row 'commit)))
   ((composition-row-tag row) (list 'tag (composition-row-tag row)))
   ((composition-row-version row) (list 'version (composition-row-version row)))
   (else #f)))

(define (missing-answer row from)
  (list (list 'name (composition-row-name row))
        (list 'asked (row-pin row))
        (list 'from from)))

(define (channel-provide row)
  "The channel answers from the evidence its build recorded with the package."
  (let ((evidence (evidence-of (composition-row-name row))))
    (if evidence
        (list 'resolved (list (list 'module (field-of evidence 'module))
                              (list 'evidence evidence)))
        (list 'missing (missing-answer row 'channel)))))

(define (directory-provide row)
  "A directory answers from the modules its load path holds, and offers no evidence."
  (let ((module-name (module-for-name (composition-row-name row))))
    (if module-name
        (list 'resolved (list (list 'module module-name) (list 'evidence #f)))
        (list 'missing (missing-answer row 'directory)))))

;; The providers composition asks, in order.
(define composition-providers
  (make-parameter (list (provider 'channel channel-provide)
                        (provider 'directory directory-provide))))

(define (resolve-row row)
  "ROW with the module that provides it and the evidence recorded for it, from the first
   provider that can answer; a row no provider supplies raises what was asked and from
   where."
  (let loop ((ps (composition-providers)) (missing '()))
    (if (null? ps)
        (throw 'composition-missing (reverse missing))
        (let ((answer ((provider-resolve (car ps)) row)))
          (if (eq? (car answer) 'resolved)
              (let ((fields (cadr answer)))
                (append row (list (list 'module (field-of fields 'module))
                                  (list 'evidence (field-of fields 'evidence)))))
              (loop (cdr ps) (cons (cadr answer) missing)))))))

;; ---------------------------------------------------------------------------
;; Step 4 — check
;; ---------------------------------------------------------------------------

(define (check-rows rows)
  "The rows, or a construction failure: every declared dependency has a provider."
  (let* ((ids (map composition-row-id rows))
         (declared (append-map composition-row-inject rows))
         (missing (remove (lambda (d) (memq d ids)) declared)))
    (when (pair? missing)
      (throw 'loader-missing-provider
             (format #f "no provider for ~a" (car missing))))
    ;; A duplicate id would make "the row for this id" ambiguous, and replacement is keyed
    ;; by id.
    (let ((dupes (filter (lambda (x) (> (count (lambda (y) (equal? x y)) ids) 1))
                         (delete-duplicates ids))))
      (when (pair? dupes)
        (throw 'composition-duplicate-id
               (format #f "duplicate component id ~a" (car dupes)))))
    ;; instance.md: a row names the version it asks for. A resolver that ignored the field
    ;; would answer a request for one version with whatever is installed, and the document
    ;; would say something nothing checks.
    (for-each (lambda (row)
                (let* ((module-name (composition-row-module row))
                       (iface (resolve-interface module-name))
                       (v (module-variable iface 'component-version))
                       (commit (row-field row 'commit))
                       (tag (composition-row-tag row))
                       (evidence (row-field row 'evidence)))
                  ;; assembly.md: a tag or a commit row is checked against evidence recorded
                  ;; with the package. A component installed without it cannot answer, and the
                  ;; failure names what is missing rather than passing an unchecked claim.
                  (when (or commit tag)
                    (unless evidence
                      (throw 'composition-no-evidence
                             (format #f "~a carries no evidence, so ~a cannot be checked"
                                     (composition-row-name row)
                                     (or commit tag))))
                    (let ((built (field-of evidence 'commit))
                          (tags (or (field-of evidence 'tags) '())))
                      (cond
                       ;; A commit is the content: the row asks for exactly the commit the
                       ;; package was built from, or the answer is a mismatch.
                       (commit
                        (unless (equal? commit built)
                          (throw 'composition-commit-mismatch
                                 (format #f "~a was built from ~a, the document asks for ~a"
                                         (composition-row-name row) built commit))))
                       ;; A tag names a commit at the build; one the build did not record is
                       ;; a tag that has moved since, and the answer is stale, not wrong.
                       (tag
                        (unless (member tag tags)
                          (throw 'composition-tag-mismatch
                                 (format #f "~a was built from ~a with tags ~s, and the document asks for ~a"
                                         (composition-row-name row) built tags tag)))))))
                  ;; A commit decides over a tag, which decides over a version: a commit
                  ;; states what the content is, a tag names that content, and a version is
                  ;; the module's own statement about it.
                  (when (and v (not commit) (not tag))
                    (let ((installed ((variable-ref v))))
                      (when (not (string=? installed (composition-row-version row)))
                        (throw 'composition-version-mismatch
                               (format #f "~a is ~a, the document asks for ~a"
                                       (composition-row-name row)
                                       installed
                                       (composition-row-version row))))))))
              rows)
    rows))

;; ---------------------------------------------------------------------------
;; The composition
;; ---------------------------------------------------------------------------

(define (composition-servers-of doc)
  "The resident servers a document declares: the serve clauses its profile form names,
   replaced or extended by the document's own `(serve NAME)` clauses. An ipsitas that names
   no serve has only its profile's.

   At the top level `(serve acp)` is one value (`document-field` returns its tail), so the
   walk accepts a bare name as well as a list of them."
  (let ((profile (document-value doc 'profile))
        (own (document-field doc 'serve)))
    (append (if profile (profile-servers-of profile) '())
            (cond ((not own) '())
                  ((pair? own) (map (lambda (s) (if (pair? s) (cadr s) s))
                                    own))
                  (else '())))))

(define (composition-compose doc)
  "A document becomes rows. No module is opened by this call beyond reading a profile or a
   bundle's exported data, and applying it again yields the same rows."
  (let* ((expanded (expand doc))
         (patched (apply-patch expanded doc))
         (resolved (map resolve-row patched)))
    (check-rows resolved)))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-composition))
(define (component-version) "0.2.0")

(define (composition-service)
  "What a consumer of this component may call. Composition is a function, so the service is
   the function and nothing else."
  (list 'service
        (cons 'compose composition-compose)
        (cons 'rows composition-rows-of)))

(define (composition-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (ctx-provide ctx 'eutopia-composition (composition-service)))
