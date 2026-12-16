;;; eutopia-home — where a deployment's data lives.
;;;
;;; A deployment is one instance, and one instance is one agent: its name (the ipsitas
;;; `instance` declares) names the directory its data lives in. This module is the one
;;; place that computes that directory; nothing here is a component and nothing is
;;; configured by a row — a directory is process policy, not row configuration.
;;;
;;; Defaults, by platform:
;;;   Linux / macOS / BSD   $XDG_DATA_HOME/eutopia/<name>  (or ~/.local/share/eutopia/<name>)
;;;   Windows               %LOCALAPPDATA%\eutopia\<name>
;;; and the shared agents root is ~/.agents on every platform.
;;;
;;; Two environment variables override the defaults, on every platform:
;;;   EUTOPIA_HOME          the whole deployment directory (the <name> level replaced)
;;;   EUTOPIA_AGENTS_HOME   the shared agents directory

(define-module (eutopia home)
  #:use-module (srfi srfi-13)
  #:use-module (ice-9 regex)
  #:export (eutopia-home eutopia-agents-home eutopia-home-name
            eutopia-state-dir
            ;; keyword forms
            name))

(define-syntax name
  (syntax-rules () ((_ value) (list 'name value))))

(define (env name)
  (let ((v (getenv name)))
    (and v (not (string-null? (string-trim v)))
         (string-trim-both v))))

(define (home-dir) (or (env "HOME") (env "USERPROFILE") "/tmp"))

(define (expand-tilde p)
  "A leading ~/ (or ~\\ on Windows) is the user's home."
  (if (or (string-prefix? "~/" p) (string-prefix? "~\\" p))
      (string-append (home-dir) (substring p 1))
      (if (string=? p "~") (home-dir) p)))

(define (windows?)
  (let ((os (env "OS")))
    (and os (string-prefix? "Windows" os))))

(define (xdg-data-home)
  (or (env "XDG_DATA_HOME")
      (string-append (home-dir) "/.local/share")))

(define (platform-default-root name)
  "The default directory for NAME, by platform: XDG on Unix, LOCALAPPDATA on Windows."
  (if (windows?)
      (string-append (or (env "LOCALAPPDATA") (string-append (home-dir) "\\AppData\\Local"))
                     "\\eutopia\\" name)
      (string-append (xdg-data-home) "/eutopia/" name)))

(define (eutopia-home agent-name)
  "The directory AGENT-NAME's deployment data lives in.

   $EUTOPIA_HOME, when set, is that directory as it stands — the name level replaced — on
   every platform. Otherwise the platform default, and NAME is its last segment."
  (let ((override (env "EUTOPIA_HOME")))
    (cond
     (override (expand-tilde override))
     (agent-name (platform-default-root agent-name))
     (else (error "eutopia-home: a deployment needs a name")))))

(define (eutopia-agents-home)
  "The shared agents directory: $EUTOPIA_AGENTS_HOME, or ~/.agents."
  (let ((override (env "EUTOPIA_AGENTS_HOME"))
        (override2 (env "AGENTS_HOME")))
    (expand-tilde (or override override2 (string-append (home-dir) "/.agents")))))

(define (eutopia-state-dir agent-name)
  "The session records' directory for AGENT-NAME: <its home>/sessions."
  (string-append (eutopia-home agent-name) "/sessions"))

(define (eutopia-home-name agent-name)
  "The name that names the last segment of AGENT-NAME's home: the name as a directory-safe
   form. A name with separators is not a directory; it is refused rather than escaped."
  (when (or (string-index agent-name #\/) (string-index agent-name #\\))
    (error "eutopia-home: a deployment name carries no path separator" agent-name))
  agent-name)
