;;; eutopia-agent-instructions — text contributed, never assembled.
;;;
;;; Written from docs/reference/agent.md §Contributing text.
;;;
;;; This component loads instruction files and contributes their text to the context. It does
;;; not build a prompt: `system-prompt-assemble` is the only operation that does, and a second
;;; assembler would be a second answer to what the prompt is.

(define-module (eutopia agent-instructions)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (ice-9 rdelim)
  #:export (agent-instructions-load agent-instructions-contribute
            agent-instructions-contributed
            ;; keyword forms
            workspace agent instructions))

(define-syntax workspace
  (syntax-rules () ((_ value) (list 'workspace value))))
(define-syntax agent
  (syntax-rules () ((_ value) (list 'agent value))))
(define-syntax instructions
  (syntax-rules () ((_ value) (list 'instructions value))))

(define (field fields key)
  (let ((p (assq key fields)))
    (and p (cadr p))))

;; The file names an instruction file may carry, in the order they are looked for. A workspace
;; may carry more than one; all of them load.
(define *instruction-names* '("AGENTS.md" "AGENTS.local.md" "CLAUDE.md"))

(define (agent-instructions-load . fields)
  "Load instruction files from WORKSPACE. Returns the instructions found, each with the path it
   came from, because a later reader decides whether it applies."
  (let ((ws (field fields 'workspace)))
    (when (not ws) (error "agent-instructions: a load needs a workspace"))
    (when (not (file-exists? ws))
      (error "agent-instructions: no workspace at " ws))
    (let loop ((names *instruction-names*) (acc '()))
      (cond
       ((null? names) (reverse acc))
       (else
        (let ((p (string-append ws "/" (car names))))
          (loop (cdr names)
                (if (file-exists? p)
                    (cons (list 'instruction
                                (list 'path p)
                                (list 'text (call-with-input-file p read-string)))
                          acc)
                    acc))))))))

(define *contributed* '())

(define (agent-instructions-contribute agent-entry ins)
  "Contribute instruction text to an agent's context. Contributing is not assembling."
  (set! *contributed* (cons (cons agent-entry ins) *contributed*))
  (length *contributed*))

(define (agent-instructions-contributed)
  "What has been contributed, so the assembler can read it."
  (reverse *contributed*))
