(in-package #:rfst-prototype)

;;; Constraint generation

(deftype slot-kind ()
  "Kinds of capture slots within a `body'."
  `(member :local :captured))

(deftype slot ()
  "Capture slots of a `body'."
  `(tuple slot-kind (integer 0)))

(deftype instruction ()
  "Types of instructions within `inst-block'."
  `(or
    (tuple (eql :bind) (integer 0))
    (tuple (eql :load) slot-kind (integer 0))
    (tuple (eql :call) slot-kind (integer 0))
    (tuple (eql :push-data) (or boolean integer string))
    (tuple (eql :call-addition))
    (tuple (eql :call-subtraction))
    (tuple (eql :call-eq))
    (tuple (member :call-vmake :call-vpush))
    (tuple (member :make-closure :make-recursive-closure) body)))

(deftype terminator-jump ()
  "Terminator that jumps to another block."
  `(tuple (eql :jump) (satisfies inst-block-p)))

(deftype terminator-branch ()
  "Terminator that branches to another block based on the boolean value popped
from the stack."
  `(tuple (eql :branch) (satisfies inst-block-p) (satisfies inst-block-p)))

(deftype terminator ()
  "Types of terminators for `inst-block'."
  `(or (eql :end)
       terminator-jump
       terminator-branch))

(deftype inst-block ()
  "A collection of `instruction's with a `terminator'."
  `(tuple (list+ instruction) terminator))

(fn inst-block-p (obj) (-> (t) boolean)
  (typep obj 'inst-block))

(deftype body ()
  "A body of SIR code, composed of a number of local variables, capture `slot's,
and a sequence of `inst-block's."
  `(tuple
    (integer 0)
    (list+ slot)
    inst-block))

;; A body contains a local count, capture sources, and blocks.
;; Each block pairs an instruction list with a terminator.
(fn straight-body (local-count instructions &optional captures (terminator :end))
    (-> ((integer 0) (list+ instruction) &optional (list+ slot) terminator)
        body)
  "Construct a `body' with the given `local-count', a single block of
`instructions' that terminate in :end, and given `captures'."
  (list local-count captures (list instructions terminator)))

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

(fn constrain-closure (body recursive-p analysis locals captures)
    (-> (body boolean analysis (list+ value-type) (list+ value-type)) row-cons)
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
            (second body)))
         (boundary (copy-supply supply))
         (child (constrain-body body supply child-captures)))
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

;; (constrain-instruction '(:push-data nil) (make-analysis) nil nil)

(fn constrain-instruction (instruction analysis locals captures)
    (-> (instruction analysis (list+ value-type) (list+ value-type))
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
      (:call-addition (constrain-call :addition analysis))
      (:call-subtraction (constrain-call :subtraction analysis))
      (:call-eq (constrain-call :eq analysis))
      (:call-vmake (constrain-call :vmake analysis))
      (:call-vpush (constrain-call :vpush analysis))
      ((:make-closure :make-recursive-closure)
       (constrain-closure (first args) (eq op :make-recursive-closure)
                          analysis locals captures)))))

(fn constrain-body (body &optional (supply (make-supply)) captures)
    (-> (body &optional supply (list+ value-type)) analysis)
  "Constrain the given `body' by traversing through and analysing its accessible
blocks, constraining their instructions and producing an `analysis'."
  (dlet* (((local-count capture-sources entry) body)
          (locals (loop :repeat local-count :collect (fresh-type supply))))
    (labels
        ((constrain-block (b &optional (input (fresh-row supply)))
           (dlet* (((insts term) b)
                   (analysis (make-analysis :supply supply :input input :output input)))
             (dolist (inst insts)
               (constrain-instruction inst analysis locals captures))
             (etypecase term
               ((eql :end)
                ;; Constrain body's overall output row by the current output
                ;; row.
                )
               (terminator-jump
                ;; The current output row is the input row for the jumped block.
                (let ((sub-analysis (constrain-block (second term)
                                                     (analysis-output analysis))))
                  (setf (analysis-output analysis) (analysis-output sub-analysis)
                        (analysis-constraints analysis)
                        (append (analysis-constraints sub-analysis)
                                (analysis-constraints analysis))
                        (analysis-closure-bodies analysis)
                        (append (analysis-closure-bodies sub-analysis)
                                (analysis-closure-bodies analysis)))))
               (terminator-branch
                (destructuring-bind (tag true false) term
                  (declare (ignore tag))
                  ;; Pop a type off the stack and correlate it to :bool (this is
                  ;; the condition).
                  (push
                   (list :type= :bool (pop-type analysis))
                   (analysis-constraints analysis))
                  ;; Then separately analyse the two sub-blocks using the
                  ;; current output as their inputs
                  (let* ((true-analysis (constrain-block true (analysis-output analysis)))
                         (false-analysis (constrain-block false (analysis-output analysis)))
                         (true-output (analysis-output true-analysis))
                         (false-output (analysis-output false-analysis))
                         (result (fresh-row supply)))
                    (setf
                     ;; Overall output of the analysis is the JOIN of the outputs of the branches.
                     (analysis-output analysis) result
                     ;; Push all the new constraints into the store.
                     (analysis-constraints analysis)
                     (append (analysis-constraints false-analysis)
                             (analysis-constraints true-analysis)
                             (list (list :join-rows true-output false-output result))
                             (analysis-constraints analysis))
                     ;; Push all new closure body analysis into the store.
                     (analysis-closure-bodies analysis)
                     (append (analysis-closure-bodies false-analysis)
                             (analysis-closure-bodies true-analysis)
                             (analysis-closure-bodies analysis)))))))
             analysis)))
      (constrain-block entry))))
