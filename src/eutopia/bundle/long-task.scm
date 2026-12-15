;;; (eutopia bundle long-task) — what 0.4.0 adds.
;;;
;;; assembly.md §Bundles and profiles are modules: a bundle exports its rows, and a row with
;;; an id an earlier bundle already carries replaces it. This bundle carries the components
;;; 0.4.0 declares: the child agent and the goal that advances across rounds, background
;;; jobs, and the storage layer through which they record.

(define-module (eutopia bundle long-task)
  #:export (bundle-rows))

(define bundle-rows
  '((component (id subagent)
               (name eutopia-subagent)
               (version "0.1.0")
               (inject agent agent-loop))
    (component (id tool-subagent)
               (name eutopia-tool-subagent)
               (version "0.1.0")
               (inject subagent tools))
    (component (id goal)
               (name eutopia-goal)
               (version "0.1.0"))
    (component (id jobs)
               (name eutopia-jobs)
               (version "0.1.0"))
    (component (id storage)
               (name eutopia-storage)
               (version "0.1.0"))
    (component (id spill)
               (name eutopia-spill)
               (version "0.1.0"))
    (component (id attachment)
               (name eutopia-attachment)
               (version "0.1.0"))
    (component (id workspace)
               (name eutopia-workspace)
               (version "0.1.0"))))
