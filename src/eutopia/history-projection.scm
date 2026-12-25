;;; A connector for the history projection.
;;; It writes the shape of the projected history items: protocol.md §Attach and history says
;;; `items` are "projected messages, each with seq and kind"; §Updates names the kinds
;;; message / tool-call / result / done and their fields.
;;;
;;; This module takes an entry off the record (session.scm) and answers the update-shaped
;;; item the wire would have sent for it.
(define-module (eutopia history-projection)
  #:use-module (srfi srfi-1)
  #:use-module (eutopia session)
  #:export (entry->update visible-entry?))

;; A call-only reply is part of the model transcript, not another bubble.
(define (visible-entry? e)
  (case (entry-kind-of e)
    ((reply) (not (equal? (text-of (entry-content-of e)) "")))
    ((task input tool-call tool-result todo summary conclusion) #t)
    (else #f)))

(define (field content key)
  (let ((p (and (list? content) (assq key (filter pair? content)))))
    (and p (cdr p))))

(define (text-of content)
  "A textual value: a string as it is, an alist's text, or something printed."
  (cond ((string? content) content)
        ((and (list? content) (pair? (assq 'text content))) (field content 'text))
        (else (format #f "~a" content))))

(define (attachments-of content)
  (let ((p (and (list? content) (assq 'attachments content))))
    (and p (cdr p))))

(define (with-attachments update content)
  (let ((attachments (attachments-of content)))
    (if attachments
        (append update (list (cons 'attachments (list->vector attachments))))
        update)))

(define (entry->update seq e)
  "The protocol-shaped item for record entry E at SEQ."
  (let ((kind (entry-kind-of e))
        (content (entry-content-of e)))
    (cond
     ;; a task or an input is a user message
     ((memq kind '(task input))
      (with-attachments
       (list (cons 'seq seq)
             (cons 'kind "message")
             (cons 'role "user")
             (cons 'text (text-of content))
             (cons 'message-id (entry-id-of e))
             (cons 'delta #f))
       content))
     ;; a reply is the assistant's message (text, maybe with calls)
     ((eq? kind 'reply)
      (list (cons 'seq seq)
            (cons 'kind "message")
            (cons 'role "assistant")
            (cons 'text (text-of content))
            (cons 'message-id (entry-id-of e))
            (cons 'delta #f)))
     ;; a conclusion is the ending of the turn
     ((eq? kind 'conclusion)
      (list (cons 'seq seq)
            (cons 'kind "done")
            (cons 'state "concluded")))
     ;; a summary is a message the model reads
     ((eq? kind 'summary)
      (list (cons 'seq seq)
            (cons 'kind "message")
            (cons 'role "assistant")
            (cons 'text (text-of content))
            (cons 'message-id (entry-id-of e))
            (cons 'delta #f)))
     ;; a tool call carries id, name, arguments
     ((eq? kind 'tool-call)
      (let ((id (field content 'id))
            (name (field content 'name))
            (args (field content 'arguments)))
        (list (cons 'seq seq)
              (cons 'kind "tool-call")
              (cons 'id (if id (format #f "~a" id) ""))
              (cons 'name (if name (format #f "~a" name) ""))
              (list 'arguments args))))
     ;; a result answers one call
     ((eq? kind 'tool-result)
      (list (cons 'seq seq)
            (cons 'kind "result")
            (cons 'id (let ((v (field content 'id))) (if v (format #f "~a" v) "")))
            (cons 'status (format #f "~a" (or (field content 'status) 'ok)))
            (cons 'content (text-of content))))
     ;; a todo snapshot is the whole list: the record keeps snapshots and the last one wins,
     ;; so one update carries the list the model last wrote (protocol.md §Updates). The items
     ;; are the entry's own; a status is carried as written and none is added to an item that
     ;; named none.
     ((eq? kind 'todo)
      (let* ((snapshot (field content 'todo))
             (items (if (and (pair? snapshot) (eq? (car snapshot) 'list))
                        (cdr snapshot)
                        snapshot)))
        (list (cons 'seq seq)
              (cons 'kind "todo")
              (cons 'items (if (list? items) (list->vector items) (vector))))))
     ;; Whatever else the record holds is not something a surface carries. The projection is a
     ;; view of the record, not a copy of it: usage, compact and a component's `plugin:` entries
     ;; are bookkeeping the record keeps and the surface passes over. There is no answer here,
     ;; not an empty one — a caller that got an item would draw a bubble for it.
     (else #f))))
