(in-package #:rfst-prototype)

;;; Experiments

(fn curry-body (curried-id) (-> (body-id) body)
  "Construct the 1D curry operator."
  (straight-body 2 `((:bind 0) (:bind 1) (:make-closure ,curried-id))))

(defparameter *curried-body*
  (straight-body 0
                 '((:load :captured 1) (:call :captured 0))
                 '((:local 0) (:local 1)))
  "Body for the 1D `curry' function.")

(fn use-curry-with (target &rest bodies) (-> (instruction &rest body) sir-module)
  "Apply curry to a fixed argument and TARGET, then call the result."
  (let ((entry (straight-body 2
                              `((:push-data "argument") ,target
                                (:make-closure 1) (:bind 0) (:call :local 0)
                                (:bind 1) (:call :local 1)))))
    (coerce (list* entry (curry-body 2) *curried-body* bodies) 'simple-vector)))

(fn close-entry (body) (-> (body) analysis)
  "Constrain the entry stack to the empty row."
  (let ((analysis (constrain-body (vector body))))
    (push (list :row= (analysis-input analysis) :empty)
          (analysis-constraints analysis))
    analysis))

(fn range-body () (-> () body)
  (blocks-body 4 nil
               '(((:bind 0) (:bind 1) (:bind 2) (:bind 3)
                  (:call :local 2) (:call :local 3) (:call-eq))
                 (:branch 1 2))
               '(((:call :local 1) (:call :local 3) (:call-vpush)) :end)
               '(((:call :local 3) (:push-data 1) (:call-subtraction)
                  (:call :local 2) (:call :local 1) (:call :local 3)
                  (:call-vpush) (:call :local 0)) :end)))

(deftype module-case () '(tuple string sir-module))

(defparameter *module-cases*
  (list
   (list "Self assign"
         (vector (straight-body 1 '((:bind 0) (:load :local 0)))))
   (list "Two way assignment"
         (vector (straight-body 2 '((:bind 0) (:load :local 0) (:bind 1)
                                    (:load :local 1) (:bind 0) (:load :local 0)))))
   (list "Sequential assign"
         (vector (straight-body 3 '((:bind 0) (:load :local 0)
                                    (:bind 1) (:load :local 1)
                                    (:bind 2) (:load :local 2)))))
   (list "DROP"
         (vector (straight-body 1 '((:bind 0)))))
   (list "DUP"
         (vector (straight-body 1 '((:bind 0) (:load :local 0) (:load :local 0)))))
   (list "ROT"
         (vector (straight-body 3 '((:bind 0) (:bind 1) (:bind 2)
                                    (:load :local 1) (:load :local 0) (:load :local 2)))))
   (list "Push integer, bind, load"
         (vector (straight-body 1 '((:push-data 42) (:bind 0) (:load :local 0)))))
   (list "Integer versus atom"
         (vector (straight-body 1 '((:push-data 42) (:bind 0) (:push-data "foo") (:bind 0)))))
   (list "Call inert local"
         (vector (straight-body 1 '((:push-data 42) (:bind 0) (:call :local 0)))))
   (list "Load inert local"
         (vector (straight-body 1 '((:push-data 42) (:bind 0) (:load :local 0)))))
   (list "Call addition"
         (vector (straight-body 0 '((:push-data 2) (:push-data 3) (:call-addition)))))
   (list "Call addition with atom"
         (vector (straight-body 0 '((:push-data 2) (:push-data "foo") (:call-addition)))))
   (list "Call addition by binding"
         (vector (straight-body 1 '((:load-primitive :addition) (:bind 0)
                                    (:push-data 2) (:push-data 3) (:call :local 0)))))
   (list "Contradiction in an unused closure"
         (vector (straight-body 0 '((:make-closure 1)))
                 (straight-body 0 '((:push-data 2) (:push-data "foo") (:call-addition)))))
   (list "Polymorphic `force'"
         (let ((force (straight-body 1 '((:bind 0) (:call :local 0))))
               (drop (straight-body 1 '((:bind 0)))))
           (vector (straight-body 1 '((:make-closure 1) (:bind 0)
                                      (:push-data 0) (:call :local 0)
                                      (:make-closure 2) (:call :local 0)))

                   force drop)))
   (list "Polymorphic self-application"
         (let ((self-apply (straight-body 1 '((:bind 0) (:load :local 0) (:call :local 0)))))
           (vector (straight-body 1 '((:make-closure 1) (:bind 0) (:load :local 0)
                                      (:call :local 0)))
                   self-apply)))
   (list "Call closure without captures"
         (vector (straight-body 1 '((:make-closure 1) (:bind 0) (:call :local 0)))
                 (straight-body 0 '((:push-data 7)))))
   (list "Finite recursive closure effect"
         (vector (straight-body 1 '((:make-recursive-closure 1) (:bind 0) (:call :local 0)))
                 (straight-body 1 '((:bind 0) (:push-data 7)))))
   (list "Self-call equation (divergent at runtime)"
         (vector (straight-body 1 '((:make-recursive-closure 1) (:bind 0) (:call :local 0)))
                 (straight-body 1 '((:bind 0) (:call :local 0)))))
   (list "Call unknown local"
         (vector (straight-body 1 '((:bind 0) (:call :local 0)))))
   (list "Captured integer through closure"
         (vector (straight-body 2 '((:push-data 7) (:bind 0) (:make-closure 1)
                                    (:bind 1) (:call :local 1)))
                 (straight-body 0 '((:load :captured 0)) '((:local 0)))))
   (list "Capture forwarded through two closures"
         (vector (straight-body 3 '((:push-data "foo") (:bind 0) (:make-closure 1)
                                    (:bind 1) (:call :local 1) (:bind 2) (:call :local 2)))
                 (straight-body 0 '((:make-closure 2)) '((:local 0)))
                 (straight-body 0 '((:load :captured 0)) '((:captured 0)))))
   (list "Curry body keeps its call obligation"
         (vector (curry-body 1) *curried-body*))
   (list "Curry with inert target" (use-curry-with '(:push-data 3)))
   (list "Curry with closure that pushes"
         (use-curry-with '(:make-closure 3) (straight-body 0 '((:push-data 3)))))
   (list "Curry with closure that consumes argument"
         (use-curry-with '(:make-closure 3) (straight-body 1 '((:bind 0)))))
   (list "One curry closure at different target types"
         (vector (straight-body 5 '((:make-closure 1) (:bind 0)
                                    (:push-data "first") (:push-data 3)
                                    (:call :local 0) (:bind 1) (:call :local 1)
                                    (:bind 2) (:bind 3) (:push-data "second")
                                    (:make-closure 3) (:call :local 0)
                                    (:bind 4) (:call :local 4)))
                 (curry-body 2)
                 *curried-body*
                 (straight-body 1 '((:bind 0)))))
   (list "Simple jump"
         (vector (blocks-body 1 nil
                              '(((:bind 0)) (:jump 1))
                              '(((:load :local 0) (:push-data 1) (:call-addition)) :end))))
   (list "Multi-hop jump"
         (vector (blocks-body 0 nil
                              '(nil (:jump 1))
                              '(((:push-data 10)) (:jump 2))
                              '(((:push-data 20)) :end))))
   (list "Branch equal rows"
         (vector (blocks-body 0 nil
                              '(nil (:branch 1 2))
                              '(((:push-data 10)) :end)
                              '(((:push-data 20)) :end))))
   (list "Branch mixed rows"
         (vector (blocks-body 0 nil
                              '(nil (:branch 1 2))
                              '(((:push-data 10)) :end)
                              '(((:push-data "atom")) :end))))
   (list "Branch jump arm"
         (vector (blocks-body 0 nil
                              '(nil (:branch 1 2))
                              '(nil (:jump 3))
                              '(((:push-data 20)) :end)
                              '(((:push-data 10)) :end))))
   (list "Branch deferred rows"
         (vector (blocks-body 0 nil
                              '(nil (:branch 1 2))
                              '(((:push-data 1) (:push-data 2) (:call-addition)) :end)
                              '(((:push-data 3) (:push-data 4) (:call-addition)) :end))))
   (list "Shared continuation"
         (vector (blocks-body 0 nil
                              '(nil (:branch 1 2))
                              '(((:push-data 10)) (:jump 3))
                              '(((:push-data "atom")) (:jump 3))
                              '(((:push-data 1)) :end))))
   (list "Deferred join through a closure"
         (vector (straight-body 1 '((:make-closure 1) (:bind 0) (:call :local 0)))
                 (blocks-body 0 nil
                              '(nil (:branch 1 2))
                              '(((:call-addition)) :end)
                              '(((:call-eq)) :end))))
   (list "Int force"
         (vector (straight-body 1 '((:bind 0) (:call :local 0)
                                    (:push-data 1) (:call-addition)))))
   (list "Recursive sum"
         (vector (straight-body 1 '((:make-recursive-closure 1) (:bind 0)
                                    (:push-data 10) (:call :local 0)))
                 (blocks-body 2 nil
                              '(((:bind 0) (:bind 1) (:load :local 1)
                                 (:push-data 0) (:call-eq))
                                (:branch 1 2))
                              '(((:push-data 0)) :end)
                              '(((:load :local 1) (:push-data 1) (:call-subtraction)
                                 (:call :local 0) (:load :local 1) (:call-addition))
                                :end))))
   (list "Recursive tail sum"
         (vector (straight-body 1 '((:make-recursive-closure 1) (:bind 0)
                                    (:push-data 0) (:push-data 10) (:call :local 0)))
                 (blocks-body 3 nil
                              '(((:bind 0) (:bind 1) (:bind 2) (:load :local 1)
                                 (:push-data 0) (:call-eq))
                                (:branch 1 2))
                              '(((:load :local 2)) :end)
                              '(((:load :local 2) (:load :local 1) (:call-addition)
                                 (:load :local 1) (:push-data 1) (:call-subtraction)
                                 (:call :local 0))
                                :end))))
   (list "Loop tail sum"
         (let ((recursive-sum (blocks-body 2 nil
                                           '(((:bind 0) (:bind 1) (:load :local 0)
                                              (:push-data 0) (:call-eq))
                                             (:branch 1 2))
                                           '(((:load :local 1))
                                             :end)
                                           '(((:load :local 1) (:load :local 0) (:call-addition)
                                              (:load :local 0) (:push-data 1) (:call-subtraction))
                                             (:jump 0))))
               (main (straight-body 1 '((:make-closure 1) (:bind 0)
                                        (:push-data 0) (:push-data 10) (:call :local 0)))))
           (vector main recursive-sum)))
   (list "Recursive tail sum forced"
         (let ((force (straight-body 1 '((:bind 0) (:call :local 0))))
               (tail-sum (blocks-body 3 '((:local 0))
                                      '(((:bind 0) (:bind 1) (:bind 2) (:load :local 1)
                                         (:push-data 0) (:call-eq))
                                        (:branch 1 2))
                                      '(((:load :local 2)) :end)
                                      '(((:load :local 2) (:load :local 1) (:call-addition)
                                         (:load :local 1) (:push-data 1) (:call-subtraction)
                                         (:load :local 0) (:call :captured 0))
                                        :end)))
               (main (straight-body 2 '((:make-closure 1) (:bind 0)
                                        (:make-recursive-closure 2) (:bind 1)
                                        (:push-data 0) (:push-data 10) (:call :local 1)))))
           (vector main force tail-sum)))
   (list "Recursive vector range"
         (vector (straight-body 2 '((:push-data 10) (:push-data 1) (:push-data 0)
                                    (:call-vmake) (:make-recursive-closure 1)
                                    (:bind 0) (:call :local 0)))
                 (range-body)))
   (list "Curried vector range"
         (vector (straight-body 2 '((:make-closure 1) (:bind 0)
                                    (:push-data 10) (:push-data 0)
                                    (:make-closure 2) (:make-recursive-closure 3)
                                    (:call :local 0) (:bind 1) (:call :local 1)))
                 (curry-body 4)
                 (straight-body 0 '((:push-data 0) (:call-vmake)))
                 (range-body)
                 *curried-body*)))
  "Test modules with entry body zero.")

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

(fn check-mixed-range (factory-body) (-> (body) null)
  "Check the range worker against a declared mixed accumulator."
  (let* ((supply (make-supply))
         (module (vector (range-body) factory-body))
         (boundary (copy-supply supply))
         (factory (generalise-effect (constrain-body module 1 supply) boundary))
         (tail (fresh-row supply))
         (output (fresh-row supply))
         (arguments (row-cons :int (row-cons :int tail)))
         (self (list :recursive (fresh-type supply)
                     (row-cons (list :alternatives :vector factory) arguments)
                     output))
         (worker (constrain-body module 0 supply)))
    (push (list :row= (analysis-input worker) (row-cons self (third self)))
          (analysis-constraints worker))
    (push (list :row= (analysis-output worker) output) (analysis-constraints worker))
    (push (list :call-effect self (row-cons factory arguments) output)
          (analysis-constraints worker))
    (multiple-value-bind (constraints rows types pending) (solve worker)
      (declare (ignore constraints))
      (assert (null pending))
      (assert (equal (normalise-row output rows types)
                     (row-cons :vector (normalise-row tail rows types))))))
  nil)

(fn check-terminator-cases () (-> () null)
  (labels ((prefix-row (heads tail)
             (reduce #'row-cons heads :from-end t :initial-value tail))
           (check-contradiction (module message)
             (assert (handler-case (progn (solve (constrain-body module)) nil)
                       (contradiction (failure)
                         (search message (contradiction-description failure))))
                     () "Expected a terminator contradiction containing ~S." message))
           (check-effect (module name input-heads output-heads)
             (let ((analysis (constrain-body module)))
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
    (dolist (case '(("Simple jump" (:int) (:int))
                    ("Multi-hop jump" nil (:int :int))
                    ("Branch equal rows" (:bool) (:int))
                    ("Branch mixed rows" (:bool) ((:alternatives :int :atom)))
                    ("Branch jump arm" (:bool) (:int))
                    ("Branch deferred rows" (:bool) (:int))
                    ("Deferred join through a closure" (:bool :int :int) ((:alternatives :int :bool)))
                    ("Recursive sum" nil (:int))
                    ("Recursive tail sum" nil (:int))
                    ("Loop tail sum" nil (:int))
                    ("Shared continuation" (:bool) (:int (:alternatives :int :atom)))
                    ("Recursive vector range" nil (:vector))
                    ("Curried vector range" nil (:vector))))
      (destructuring-bind (name input-heads output-heads) case
        (check-effect (second (assoc name *module-cases* :test #'string=))
                      name input-heads output-heads)))
    (let* ((module (second (assoc "Curried vector range" *module-cases* :test #'string=)))
           (bad (copy-seq module)))
      (check-mixed-range (aref module 2))
      (setf (aref bad 2) (straight-body 0 '((:push-data 0))))
      (assert (handler-case (progn (check-mixed-range (aref bad 2)) nil)
                (contradiction () t)))
      (check-contradiction bad "Type contradiction"))
    ;; Call each worker with an open stack to check its full effect.
    (dolist (case '(("Recursive tail sum" :make-recursive-closure)
                    ("Loop tail sum" :make-closure)))
      (destructuring-bind (name opcode) case
        (let* ((module (second (assoc name *module-cases* :test #'string=)))
               (caller (straight-body 1 `((,opcode 1) (:bind 0) (:call :local 0)))))
          (check-effect (vector caller (aref module 1)) name '(:int :int) '(:int)))))
    (check-contradiction
     (vector (blocks-body 0 nil '(((:push-data 1)) (:jump 0))))
     "Recursive row")
    (check-effect (vector (blocks-body 0 nil
                                       '(nil (:jump 2))
                                       '(((:push-data 1) (:call-addition)) :end)
                                       '(((:push-data 2)) :end)))
                  "Unreachable block" nil '(:int))
    (check-contradiction
     (vector (blocks-body 0 nil '(nil (:branch 1 2))
                          '(((:push-data 10)) :end) '(nil :end)))
     "different heights")
    (check-contradiction
     (vector (blocks-body 0 nil '(((:push-data 7)) (:branch 1 2))
                          '(nil :end) '(nil :end)))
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
                () "Expected the ready join to resolve.")))
    (let* ((supply (make-supply))
           (output (fresh-row supply))
           (alias (fresh-row supply))
           (tail (fresh-row supply))
           (int-row (row-cons :int tail))
           (bool-row (row-cons :bool tail))
           (feedback (list :join-rows int-row alias output))
           (analysis (make-analysis :supply supply :output output
                                    :constraints (list (list :row= alias output)
                                                       feedback
                                                       (list :join-rows output bool-row alias)))))
      (multiple-value-bind (constraints rows types pending) (solve analysis)
        (declare (ignore constraints))
        (assert (null pending))
        (assert (equal (normalise-row output rows types)
                       (row-cons '(:alternatives :int :bool) tail))))
      (let ((competing (list :join-rows bool-row (fresh-row supply) output)))
        (setf (analysis-constraints analysis)
              (list (list :row= alias output) feedback competing))
        (multiple-value-bind (constraints rows types pending) (solve analysis)
          (declare (ignore constraints))
          (assert (equal pending (list feedback competing)))
          (assert (equal (normalise-row output rows types) output))))
      (let ((cyclic (list :join-rows
                          (row-cons (list :closure :empty alias) :empty)
                          output output)))
        (setf (analysis-constraints analysis) (list (list :row= alias output) cyclic))
        (multiple-value-bind (constraints rows types pending) (solve analysis)
          (declare (ignore constraints))
          (assert (equal pending (list cyclic)))
          (assert (equal (normalise-row output rows types) output)))))
    (let* ((anchor '(:row 0))
           (result '(:row 1))
           (unrelated '(:row 2))
           (input (row-cons :atom anchor))
           (feedback (row-cons :int (row-cons :bool result))))
      (flet ((check-join (left right expected)
               (let* ((join (list :join-rows left right feedback))
                      (analysis (make-analysis :input input :output feedback
                                               :constraints (list join))))
                 (multiple-value-bind (constraints rows types pending) (solve analysis)
                   (declare (ignore constraints))
                   (assert (equal pending (unless expected (list join))))
                   (assert (equal (normalise-row result rows types)
                                  (if expected anchor result)))))))
        (check-join feedback (row-cons :int (row-cons :bool anchor)) t)
        (check-join (row-cons :int (row-cons :bool anchor)) feedback t)
        (check-join feedback (row-cons :int (row-cons :bool unrelated)) nil)
        (check-join (row-cons :int (row-cons :bool anchor))
                    (row-cons :int (row-cons :bool unrelated)) nil))))
  (let* ((output '(:row 0))
         (bounds (loop :for id :below 24
                       :for next := (row-cons (list :type (1+ id)) :empty)
                       :collect (list :type= (list :type id)
                                      (list :alternatives
                                            (list :closure :empty next)
                                            (list :closure next :empty)))))
         (join (list :join-rows output (row-cons '(:type 0) :empty) output))
         (analysis (make-analysis :output output :constraints (cons join bounds))))
    (assert (null (nth-value 3 (solve analysis)))))
  nil)
