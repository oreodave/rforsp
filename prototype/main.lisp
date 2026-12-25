;;;; Run with sbcl --script prototype-cl/main.lisp.

(load (merge-pathnames "prick.lisp" *load-truename*))

(defpackage #:rfst-prototype
  (:use #:cl #:prick))

(in-package #:rfst-prototype)

;;; Load modules in dependency order.

(load (merge-pathnames "terms.lisp" *load-truename*))
(load (merge-pathnames "constraints.lisp" *load-truename*))
(load (merge-pathnames "solver.lisp" *load-truename*))
(load (merge-pathnames "trace.lisp" *load-truename*))
(load (merge-pathnames "corpus.lisp" *load-truename*))

(fn main () (-> () null)
  (check-terminator-cases)
  (dolist (case *module-cases*)
    (destructuring-bind (name module) case
      (print-analysis name (constrain-body module) module)))
  (dolist (case *direct-cases*)
    (destructuring-bind (name analysis) case
      (print-analysis name analysis))))

(main)
