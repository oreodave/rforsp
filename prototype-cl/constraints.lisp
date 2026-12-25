(in-package #:rfst-prototype)

;;; Constraint generation

(deftype slot-kind ()
  "Kinds of capture slots within a `body'."
  `(member :local :captured))

(deftype slot ()
  "Capture slots of a `body'."
  `(tuple slot-kind (integer 0)))

(deftype body-id () '(integer 0))
(deftype block-id () '(integer 0))

(deftype instruction ()
  "Types of instructions within an instruction block."
  '(or
    (tuple (eql :bind) (integer 0))
    (tuple (eql :load) slot-kind (integer 0))
    (tuple (eql :call) slot-kind (integer 0))
    (tuple (eql :push-data) (or boolean integer string))
    (tuple (eql :load-primitive) primitive)
    (tuple (eql :call-addition))
    (tuple (eql :call-subtraction))
    (tuple (eql :call-eq))
    (tuple (member :call-vmake :call-vpush))
    (tuple (member :make-closure :make-recursive-closure) body-id)))

(deftype terminator-jump () '(tuple (eql :jump) block-id))
(deftype terminator-branch () '(tuple (eql :branch) block-id block-id))
(deftype terminator () '(or (eql :end) terminator-jump terminator-branch))
(deftype inst-block () '(tuple (list+ instruction) terminator))

(deftype body ()
  "Local count, capture sources and a block table with entry at index zero."
  '(tuple (integer 0) (list+ slot) simple-vector))

(deftype sir-module ()
  "A body table with the entry body at index zero."
  'simple-vector)

(fn blocks-body (local-count captures &rest blocks)
    (-> ((integer 0) (list+ slot) &rest inst-block) body)
  "Build a body whose block IDs are the positions in BLOCKS."
  (assert blocks () "A body needs an entry block.")
  (list local-count captures (coerce blocks 'simple-vector)))

(fn straight-body (local-count instructions &optional captures)
    (-> ((integer 0) (list+ instruction) &optional (list+ slot)) body)
  "Build a single-block body."
  (blocks-body local-count captures (list instructions :end)))

(fn push-type (type analysis) (-> (value-type analysis) row-cons)
  "Push the given `type' into the output row of `analysis'."
  (setf (analysis-output analysis) (row-cons type (analysis-output analysis))))

(fn pop-type (analysis) (-> (analysis) value-type)
  "Pop a type from the output row of `analysis'."
  (let ((output (analysis-output analysis)))
    (etypecase output
      (row-cons
       ;; Happy days! We can just pop that type straight up.
       (destructuring-bind (tag type remaining) output
         (declare (ignore tag))
         (setf (analysis-output analysis) remaining)
         type))
      ((or (eql :empty) row-variable)
       ;; To ensure a type is available to pop, we need to constrain `output' to
       ;; actually be the row [U ρ] where ρ is a new unknown row and U is a new
       ;; unknown type.

       ;; NOTE: We permit (eql :empty) as it will introduce a contradiction,
       ;; which the solver later notices and reports.
       (let* ((supply (analysis-supply analysis))
              (ρ (fresh-row supply))
              (U (fresh-type supply)))
         (push (list :row= output (row-cons U ρ))
               (analysis-constraints analysis))
         (setf (analysis-output analysis) ρ)
         U)))))


(fn slot-type (kind index locals captures)
    (-> (slot-kind (integer 0) (list+ value-type) (list+ value-type))
        value-type)
  "Get the type of the `slot' of `kind' located at `index' within the given set
of `locals' and `captures'."
  (ecase kind
    (:local (elt locals index))
    (:captured (elt captures index))))

(fn constrain-call (target analysis)
    (-> (value-type analysis) row-variable)
  "Given current output row ρ in `analysis', allocate a fresh row σ and
record CallEffect(`target', ρ, σ) in constraints.

Set the output row of `analysis' to σ i.e. `target' has been called."
  (let ((after (fresh-row (analysis-supply analysis))))
    (push (list :call-effect target (analysis-output analysis) after)
          (analysis-constraints analysis))
    (setf (analysis-output analysis) after)))

(fn constrain-closure (module body-id recursive-p analysis locals captures ancestors)
    (-> (sir-module body-id boolean analysis (list+ value-type) (list+ value-type)
         (list+ body-id)) row-cons)
  "Constrain the construction of a closure with given `body'.

Three steps:
- Get the associated type-variables for the relevant capture slots.
- Analyse `body' for input/output constraints with respect to those capture slots.
- Push the overall type of the closure onto the stack.

Manages both recursive and non-recursive closures."
  (let* ((supply (analysis-supply analysis))
         (self (when recursive-p
                 (list :recursive (fresh-type supply)
                       (fresh-row supply) (fresh-row supply))))
         (child-captures
           (mapcar
            (lambda (source)
              (destructuring-bind (kind index) source
                (slot-type kind index locals captures)))
            (second (aref module body-id))))
         (boundary (copy-supply supply))
         (child (constrain-body module body-id supply child-captures ancestors)))
    (cond
      (self
       ;; Ensure all the constraints and closure bodies analysed are supplied
       ;; back into `analysis'.
       (setf (analysis-constraints analysis)
             (append (analysis-constraints child) (analysis-constraints analysis))

             (analysis-closure-bodies analysis)
             (append (analysis-closure-bodies child)
                     (analysis-closure-bodies analysis)))
       ;; Equate the minted input/output rows of `self' to the input/output of
       ;; the `child' analysis.
       (destructuring-bind (tag type in-row out-row) self
         (declare (ignore tag type))
         (push (list :row= (analysis-input child) (row-cons self in-row))
               (analysis-constraints analysis))
         (push (list :row= (analysis-output child) out-row)
               (analysis-constraints analysis)))
       ;; Push the established type of `self' onto the stack.
       (push-type self analysis))
      (t
       ;; Push the analysis of the closure body.
       (push child (analysis-closure-bodies analysis))
       ;; Push the generalised effect
       (push-type (generalise-effect child boundary) analysis)))))

(fn constrain-instruction (instruction analysis locals captures module ancestors)
    (-> (instruction analysis (list+ value-type) (list+ value-type) sir-module (list+ body-id))
        t)
  "Constrain the given `instruction'."
  (destructuring-bind (op &rest args) instruction
    (ecase op
      (:bind
       ;; Bindings constrain the slot type - equated against the type currently
       ;; on the stack.
       (let* ((local (elt locals (first args)))
              (type (pop-type analysis))
              (equation (list :type= local type)))
         (unless (or (equal local type)
                     (member equation (analysis-constraints analysis)
                             :test #'constraint=))
           (push equation (analysis-constraints analysis)))))
      (:load
       ;; Loading is just pushing the type of the slot in question onto the
       ;; stack.
       (destructuring-bind (kind index) args
         (push-type (slot-type kind index locals captures) analysis)))
      (:call
       ;; Calling a slot requires constraining the slot in question via a
       ;; CallEffect over the current `analysis-output'.
       (constrain-call (slot-type (first args) (second args) locals captures)
                       analysis))
      (:push-data
       ;; Pushing any raw data is just [∀ T,ρ. ρ → T ρ].
       (push-type (etypecase (first args)
                    (integer :int)
                    (string :atom)
                    (boolean :bool))
                  analysis))
      (:load-primitive (push-type (first args) analysis))
      (:call-addition (constrain-call :addition analysis))
      (:call-subtraction (constrain-call :subtraction analysis))
      (:call-eq (constrain-call :eq analysis))
      (:call-vmake (constrain-call :vmake analysis))
      (:call-vpush (constrain-call :vpush analysis))
      ((:make-closure :make-recursive-closure)
       (constrain-closure module (first args) (eq op :make-recursive-closure)
                          analysis locals captures ancestors)))))

(fn join-incoming-rows (rows analysis)
    (-> ((list+ row) analysis) row)
  "Join the incoming rows in traversal order."
  (reduce (lambda (left right)
            (let ((result (fresh-row (analysis-supply analysis))))
              (push (list :join-rows left right result) (analysis-constraints analysis))
              result))
          rows))

(fn constrain-body (module &optional (body-id 0) (supply (make-supply)) captures ancestors)
    (-> (sir-module &optional body-id supply (list+ value-type) (list+ body-id)) analysis)
  "Generate constraints once per reachable block of BODY-ID."
  (when (member body-id ancestors)
    (error "Cyclic closure construction at body ~D." body-id))
  (destructuring-bind (local-count capture-sources blocks) (aref module body-id)
    (assert (= (length captures) (length capture-sources)))
    (let* ((locals (loop :repeat local-count :collect (fresh-type supply)))
           (entry (fresh-row supply))
           (analysis (make-analysis :supply supply :input entry))
           (inputs (make-array (length blocks) :initial-element nil))
           (incoming (make-array (length blocks) :initial-element nil))
           (active (make-array (length blocks) :initial-element nil))
           (ancestors (cons body-id ancestors))
           (work (list (list 0 entry)))
           (exits nil))
      ;; A nil row marks the end of a depth-first visit.
      (loop :while work
            :for (id row) := (pop work)
            :do (cond
                  ((null row) (setf (aref active id) nil))
                  ((aref active id)
                   ;; A back edge must preserve the loop header's invariant.
                   (push (list :row= (aref inputs id) row) (analysis-constraints analysis)))
                  (t
                   (push row (aref incoming id))
                   (unless (aref inputs id)
                     (setf (aref active id) t
                           (aref inputs id) (if (zerop id) entry (fresh-row supply))
                           (analysis-output analysis) (aref inputs id))
                     (push (list id nil) work)
                     (destructuring-bind (instructions terminator) (aref blocks id)
                       (dolist (instruction instructions)
                         (constrain-instruction instruction analysis locals captures module ancestors))
                       (etypecase terminator
                         ((eql :end) (push (analysis-output analysis) exits))
                         (terminator-jump
                          (push (list (second terminator) (analysis-output analysis)) work))
                         (terminator-branch
                          (push (list :type= :bool (pop-type analysis))
                                (analysis-constraints analysis))
                          (push (list (third terminator) (analysis-output analysis)) work)
                          (push (list (second terminator) (analysis-output analysis)) work))))))))
      ;; A shared continuation can receive more rows after its first visit.
      (loop :for id :from 1 :below (length blocks)
            :for rows := (aref incoming id)
            :when rows :do
              (push (list :row= (aref inputs id)
                          (join-incoming-rows (reverse rows) analysis))
                    (analysis-constraints analysis)))
      (setf (analysis-output analysis)
            (if exits (join-incoming-rows (nreverse exits) analysis)
                (fresh-row supply)))
      analysis)))
