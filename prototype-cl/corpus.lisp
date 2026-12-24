(in-package #:rfst-prototype)

;;; Experiments

(fn curry-body () (-> () body)
  "Construct a `body' for the 1D curry operator."
  (let ((curried (straight-body 0 '((:load :captured 1) (:call :captured 0))
                                '((:local 0) (:local 1)))))
    (straight-body 2 `((:bind 0) (:bind 1) (:make-closure ,curried)))))

(fn use-curry-with (target) (-> ((list+ instruction)) body)
  "Construct a `body' with a sequence of instructions `target' that are applied to
some fixed data `argument', the resulting value of which is then `curry''d.  The
resulting curry'd expression is then called."
  (straight-body 2
                 (append '((:push-data "argument")) target
                         (list (list :make-closure (curry-body)))
                         '((:bind 0) (:call :local 0)
                           (:bind 1) (:call :local 1)))))

(fn close-entry (body) (-> (body) analysis)
  "Produce an `analysis' for the given `body' where the input-row is constrained to
the empty row."
  (let ((analysis (constrain-body body)))
    (push (list :row= (analysis-input analysis) :empty)
          (analysis-constraints analysis))
    analysis))

(deftype body-case () '(tuple string body))

(defparameter *body-cases*
  (list
   (list "Self assign" (straight-body 1 '((:bind 0) (:load :local 0))))
   (list "Two way assignment"
         (straight-body 2 '((:bind 0) (:load :local 0) (:bind 1)
                            (:load :local 1) (:bind 0) (:load :local 0))))
   (list "Sequential assign"
         (straight-body 3 '((:bind 0) (:load :local 0)
                            (:bind 1) (:load :local 1)
                            (:bind 2) (:load :local 2))))
   (list "DROP" (straight-body 1 '((:bind 0))))
   (list "DUP" (straight-body 1 '((:bind 0) (:load :local 0) (:load :local 0))))
   (list "ROT" (straight-body 3 '((:bind 0) (:bind 1) (:bind 2)
                                  (:load :local 1) (:load :local 0) (:load :local 2))))
   (list "Push integer then bind"
         (straight-body 1 '((:push-data 42) (:bind 0) (:load :local 0))))
   (list "Integer versus atom"
         (straight-body 1 '((:push-data 42) (:bind 0) (:push-data "foo") (:bind 0))))
   (list "Call inert local"
         (straight-body 1 '((:push-data 42) (:bind 0) (:call :local 0))))
   (list "Load inert local"
         (straight-body 1 '((:push-data 42) (:bind 0) (:load :local 0))))
   (list "Call addition"
         (straight-body 0 '((:push-data 2) (:push-data 3) (:call-addition))))
   (list "Call addition with atom"
         (straight-body 0 '((:push-data 2) (:push-data "foo") (:call-addition))))
   (list "Contradiction in an unused closure"
         (straight-body 0
                        `((:make-closure
                           ,(straight-body 0 '((:push-data 2) (:push-data "foo")
                                               (:call-addition)))))))
   (list "Polymorphic self-application"
         (straight-body 1
                        `((:make-closure
                           ,(straight-body 1 '((:bind 0) (:load :local 0)
                                               (:call :local 0))))
                          (:bind 0) (:load :local 0) (:call :local 0))))
   (list "Call closure without captures"
         (straight-body 1
                        `((:make-closure ,(straight-body 0 '((:push-data 7))))
                          (:bind 0) (:call :local 0))))
   (list "Finite recursive closure effect"
         (straight-body 1
                        `((:make-recursive-closure
                           ,(straight-body 1 '((:bind 0) (:push-data 7))))
                          (:bind 0) (:call :local 0))))
   (list "Self-call equation (divergent at runtime)"
         (straight-body 1
                        `((:make-recursive-closure
                           ,(straight-body 1 '((:bind 0) (:call :local 0))))
                          (:bind 0) (:call :local 0))))
   (list "Call unknown local"
         (straight-body 1 '((:bind 0) (:call :local 0))))
   (list "Captured integer through closure"
         (straight-body 2
                        `((:push-data 7) (:bind 0)
                          (:make-closure
                           ,(straight-body 0 '((:load :captured 0)) '((:local 0))))
                          (:bind 1) (:call :local 1))))
   (list "Capture forwarded through two closures"
         (let* ((inner (straight-body 0 '((:load :captured 0)) '((:captured 0))))
                (outer (straight-body 0 `((:make-closure ,inner)) '((:local 0)))))
           (straight-body 3
                          `((:push-data "foo") (:bind 0) (:make-closure ,outer)
                            (:bind 1) (:call :local 1) (:bind 2) (:call :local 2)))))
   (list "Curry body keeps its call obligation" (curry-body))
   (list "Curry with inert target" (use-curry-with '((:push-data 3))))
   (list "Curry with closure that pushes"
         (use-curry-with `((:make-closure ,(straight-body 0 '((:push-data 3)))))))
   (list "Curry with closure that consumes argument"
         (use-curry-with `((:make-closure ,(straight-body 1 '((:bind 0)))))))
   (list "One curry closure at different target types"
         (straight-body 5
                        `((:make-closure ,(curry-body)) (:bind 0)
                          (:push-data "first") (:push-data 3)
                          (:call :local 0) (:bind 1) (:call :local 1) (:bind 2) (:bind 3)
                          (:push-data "second")
                          (:make-closure ,(straight-body 1 '((:bind 0))))
                          (:call :local 0) (:bind 4) (:call :local 4))))
   (list "Simple jump"
         (straight-body 1 '((:bind 0))
                        nil
                        `(:jump
                          (((:load :local 0)
                            (:push-data 1)
                            (:call-addition))
                           :end))))
   (list "Multi-hop jump"
         (straight-body 0 nil nil
                        '(:jump (((:push-data 10))
                                 (:jump (((:push-data 20)) :end))))))
   (list "Branch equal rows"
         (straight-body 0 nil nil
                        '(:branch (((:push-data 10)) :end)
                          (((:push-data 20)) :end))))
   (list "Branch mixed rows"
         (straight-body 0 nil nil
                        '(:branch (((:push-data 10)) :end)
                          (((:push-data "atom")) :end))))
   (list "Branch jump arm"
         (straight-body 0 nil nil
                        '(:branch (nil (:jump (((:push-data 10)) :end)))
                          (((:push-data 20)) :end))))
   (list "Branch deferred rows"
         (straight-body 0 nil nil
                        '(:branch
                          (((:push-data 1) (:push-data 2) (:call-addition)) :end)
                          (((:push-data 3) (:push-data 4) (:call-addition)) :end))))
   (list "Deferred join through a closure"
         (let ((child (straight-body 0 nil nil
                                     '(:branch (((:call-addition)) :end)
                                       (((:call-eq)) :end)))))
           (straight-body 1 `((:make-closure ,child) (:bind 0) (:call :local 0)))))
   (list "Int force"
         (straight-body 1 `((:bind 0)
                            (:call :local 0)
                            (:push-data 1)
                            (:call-addition))))
   (list "Recursive sum"
         (straight-body 1 `((:make-recursive-closure
                             ,(straight-body
                               2
                               '((:bind 0)
                                 (:bind 1)
                                 (:load :local 1)
                                 (:push-data 0)
                                 (:call-eq))
                               nil
                               '(:branch
                                 (((:push-data 0))
                                  :end)
                                 (((:load :local 1)
                                   (:push-data 1)
                                   (:call-subtraction)
                                   (:call :local 0)
                                   (:load :local 1)
                                   (:call-addition))
                                  :end))))
                            (:bind 0)
                            (:push-data 10)
                            (:call :local 0))))
   (list "Recursive tail sum"
         (straight-body 1 `((:make-recursive-closure
                             ,(straight-body
                               3
                               '((:bind 0)
                                 (:bind 1)
                                 (:bind 2)
                                 (:load :local 1)
                                 (:push-data 0)
                                 (:call-eq))
                               nil
                               '(:branch
                                 (((:load :local 2))
                                  :end)
                                 ((
                                   (:load :local 2)
                                   (:load :local 1)
                                   (:call-addition)
                                   (:load :local 1)
                                   (:push-data 1)
                                   (:call-subtraction)
                                   (:call :local 0))
                                  :end))))
                            (:bind 0)
                            (:push-data 0)
                            (:push-data 10)
                            (:call :local 0))))
   (list "Recursive vector range"
         (let ((range (straight-body
                       4
                       '((:bind 0) (:bind 1) (:bind 2) (:bind 3)
                         (:call :local 2) (:call :local 3) (:call-eq))
                       nil
                       '(:branch
                         (((:call :local 1) (:call :local 3) (:call-vpush)) :end)
                         (((:call :local 3) (:push-data 1) (:call-subtraction)
                           (:call :local 2) (:call :local 1) (:call :local 3)
                           (:call-vpush) (:call :local 0))
                          :end)))))
           (straight-body 2
                          `((:push-data 10)
                            (:push-data 1)
                            (:push-data 0)
                            (:call-vmake)
                            (:make-recursive-closure ,range)
                            (:bind 0)
                            (:call :local 0)
                            ))))
   (list "Curried vector range"
         (let ((curry (straight-body
                       2
                       `((:bind 0) (:bind 1)
                         (:make-closure
                          ,(straight-body
                            0
                            '((:load :captured 1)
                              (:call :captured 0))
                            '((:local 0) (:local 1)))))))
               (empty-vector (straight-body 0 `((:push-data 0) (:call-vmake))))
               (range (straight-body
                       4
                       '((:bind 0) (:bind 1) (:bind 2) (:bind 3)
                         (:call :local 2) (:call :local 3) (:call-eq))
                       nil
                       '(:branch
                         (((:call :local 1) (:call :local 3) (:call-vpush)) :end)
                         (((:call :local 3) (:push-data 1) (:call-subtraction)
                           (:call :local 2) (:call :local 1) (:call :local 3)
                           (:call-vpush) (:call :local 0))
                          :end)))))
           (straight-body 2
                          `((:make-closure ,curry)
                            (:bind 0)
                            (:push-data 10)
                            (:push-data 0)
                            (:make-closure ,empty-vector)
                            (:make-recursive-closure ,range)
                            (:call :local 0)
                            (:bind 1)
                            (:call :local 1))))))
  "Test case `body's.")

(deftype analysis-case () '(tuple string analysis))

(defparameter *direct-cases*
  (let ((r0 '(:row 0))
        (r1 '(:row 1))
        (r2 '(:row 2))
        (t0 '(:type 0))
        (t1 '(:type 1)))
    (flet ((direct (name input output &rest constraints)
             (list name (make-analysis :input input :output output
                                       :constraints constraints))))
      (list
       (direct "Constructed rows" (row-cons t0 r0) (row-cons t1 r1)
               `(:row= ,(row-cons t0 r0) ,(row-cons t1 r1)))
       (direct "Open row remains open" r0 r0)
       (direct "Open row equals empty" r0 :empty `(:row= ,r0 :empty))
       (direct "Nonempty row versus empty" (row-cons t0 :empty) :empty
               `(:row= ,(row-cons t0 :empty) :empty))
       (direct "Recursive row" r0 (row-cons t0 r0) `(:row= ,r0 ,(row-cons t0 r0)))
       (direct "Indirect recursive row" r0 r1
               `(:row= ,r0 ,(row-cons t0 r1)) `(:row= ,r1 ,r0))
       (direct "Call known closed closure" :empty r0
               `(:call-effect (:closure :empty (:cons :int :empty)) :empty ,r0))
       (direct "Mixed inert and closure target" r0 r2
               `(:call-effect (:alternatives :int (:closure ,r1 (:cons :int ,r1)))
                              ,r0 ,r2))
       (direct "Mixed target with incompatible effects" r0 r2
               `(:call-effect (:alternatives :int (:closure (:cons :int ,r1) ,r1))
                              ,r0 ,r2))
       (list "DUP on exactly empty entry"
             (close-entry (straight-body 1 '((:bind 0) (:load :local 0) (:load :local 0)))))
       (list "Push on exactly empty entry"
             (close-entry (straight-body 0 '((:push-data 42))))))))
  "Test cases that test the algebra without an attached body.")

(fn check-terminator-cases () (-> () null)
  (flet ((prefix-row (heads tail)
           (reduce #'row-cons heads :from-end t :initial-value tail))
         (check-contradiction (body message)
           (assert (handler-case (progn (solve (constrain-body body)) nil)
                     (contradiction (failure)
                       (search message (contradiction-description failure))))
                   () "Expected a terminator contradiction containing ~S." message)))
    (dolist (case '(("Simple jump" (:int) (:int))
                    ("Multi-hop jump" nil (:int :int))
                    ("Branch equal rows" (:bool) (:int))
                    ("Branch mixed rows" (:bool) ((:alternatives :int :atom)))
                    ("Branch jump arm" (:bool) (:int))
                    ("Branch deferred rows" (:bool) (:int))
                    ("Deferred join through a closure" (:bool :int :int) ((:alternatives :int :bool)))))
      (destructuring-bind (name input-heads output-heads) case
        (let ((analysis (constrain-body (second (assoc name *body-cases* :test #'string=)))))
          (multiple-value-bind (constraints rows types pending) (solve analysis)
            (declare (ignore constraints))
            (let* ((input (normalise-row (analysis-input analysis) rows types))
                   (output (normalise-row (analysis-output analysis) rows types))
                   (tail (loop :with rest := input
                               :repeat (length input-heads)
                               :do (setf rest (third rest))
                               :finally (return rest))))
              (assert (null pending) () "Unproved terminator effect for ~A." name)
              (assert (typep tail 'row-variable) () "Expected an open row for ~A." name)
              (assert (equal input (prefix-row input-heads tail))
                      () "Unexpected input row for ~A: ~S." name input)
              (assert (equal output (prefix-row output-heads tail))
                      () "Unexpected output row for ~A: ~S." name output))))))
    (check-contradiction
     (straight-body 0 nil nil '(:branch (((:push-data 10)) :end) (nil :end)))
     "different heights")
    (check-contradiction
     (straight-body 0 '((:push-data 7)) nil '(:branch (nil :end) (nil :end)))
     "Type contradiction")
    (let* ((supply (make-supply))
           (left (fresh-row supply))
           (right (fresh-row supply))
           (output (fresh-row supply))
           (pending-join (list :join-rows left right output))
           (ready-join (list :join-rows (row-cons :int :empty)
                             (row-cons :atom :empty) output))
           (analysis (make-analysis :supply supply :output output
                                    :constraints (list pending-join ready-join))))
      (multiple-value-bind (constraints rows types pending) (solve analysis)
        (declare (ignore constraints))
        (assert (equal pending (list pending-join))
                () "Expected the unresolved join to stay pending.")
        (assert (equal (normalise-row output rows types)
                       (row-cons '(:alternatives :int :atom) :empty))
                () "Expected the ready join to resolve."))))
  nil)
