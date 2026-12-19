;;;; Run with sbcl --script prototype-cl/main.lisp.

(load (merge-pathnames "prick.lisp" *load-truename*))

(defpackage #:rfst-prototype
  (:use #:cl #:prick))

(in-package #:rfst-prototype)

;; Terms are immutable tagged lists so EQUAL compares them structurally.
;; Rows are :empty, (:row id), or (:cons type tail), with the top on the left.
;; Types are keywords or tagged lists for variables, closures, and alternatives.
;; Equations keep their terms separate from the solver's substitution tables.
(deftype type-variable ()
  "Unknown type variable."
  '(tuple (eql :type) (integer 0)))

(deftype row-variable ()
  "Unknown row variable."
  '(tuple (eql :row) (integer 0)))

(deftype inference-variable ()
  "Unknown generalised variable."
  '(or type-variable row-variable))

(deftype row-cons ()
  "A specified row [σ T] for some σ,T."
  ;; SATISFIES keeps recursive checks out of SBCL's type expansion.
  '(tuple (eql :cons) (satisfies value-type-p) (satisfies row-p)))

(deftype row ()
  "A generalised row - empty, a row variable, or a row-cons."
  '(or (eql :empty)
    row-variable
    row-cons))

(deftype atomic-type ()
  "Some atomic type."
  '(member :bool :int :atom :addition :subtraction :eq))

(deftype closure-type ()
  "A closure which has effect [ρ → σ] for some ρ,σ."
  '(tuple (eql :closure) row row))

(deftype recursive-closure-type ()
  "A recursive closure which has effect [ρ → σ] for some ρ,σ.

A `type-variable' is used to describe the type of the closure passed in as the
first parameter for recursive closures.  It is presumed that the given
`type-variable' has a call effect [ρ → σ]."
  '(tuple (eql :recursive) type-variable row row))

(deftype alternatives-type ()
  "Sum type (T₁ | T₂ | ... | Tₙ) for some T₁,..,Tₙ."
  '(cons (eql :alternatives) (list+ value-type)))

(deftype effect-scheme ()
  "A re-usuable call effect qualified over `inference-variable's.
Composed of a set of `inference-variable's, input row, output row, and a
sequence of constraints.
- The `inference-variable's quantify over the rows as well as the constraints.
- The constraints are in conjunction."
  '(tuple (eql :forall) (list+ inference-variable) row row (list+ constraint)))

(deftype value-type ()
  "Generalised type for values in rFST."
  '(or atomic-type
    type-variable
    closure-type
    recursive-closure-type
    effect-scheme
    alternatives-type))

(fn value-type-p (value) (-> (t) boolean)
  "Check if `value' is a `value-type'."
  (typep value 'value-type))

(fn row-p (value) (-> (t) boolean)
  "Check if `value' is a `row'."
  (typep value 'row))

(fn row-cons (type tail) (-> (value-type row) row-cons)
  "Construct a `row-cons' from the given `type' and `tail' row."
  (list :cons type tail))

(deftype row-constraint ()
  "Equivalence constraint between two `row's."
  '(tuple (eql :row=) row row))

(deftype type-constraint ()
  "Equivalence constraint between two `value-type's."
  '(tuple (eql :type=) value-type value-type))

(deftype call-constraint ()
  "Constraint on the effect of calling some `value-type'.
This effect is [ρ → σ] for given rows ρ,σ."
  '(tuple (eql :call-effect) value-type row row))

(deftype join-constraint ()
  "Constraint joining two branch output rows into a result row."
  '(tuple (eql :join-rows) row row row))

(deftype obligation ()
  '(or call-constraint join-constraint))

(deftype constraint ()
  "Generalised types of constraints."
  '(or type-constraint row-constraint obligation))

(deftype term ()
  "Generalised type for items that may be in play within rFST."
  '(or value-type row constraint))

(defstruct supply
  "Universal supply of `type-variable's and `row-variable's."
  (next-type 0 :type (integer 0))
  (next-row 0 :type (integer 0)))

(defstruct analysis
  "Product of analysing some body of code."
  (supply (make-supply) :type supply)
  (input :empty :type row)
  (output :empty :type row)
  (constraints nil :type (list+ constraint))
  (closure-bodies nil :type (list+ analysis)))

(fn fresh-type (supply) (-> (supply) type-variable)
  "Construct and return a fresh type variable in the given `supply'."
  (prog1 (list :type (supply-next-type supply))
    (incf (supply-next-type supply))))

(fn fresh-row (supply) (-> (supply) row-variable)
  "Construct and return a fresh row variable in the given `supply'."
  (prog1 (list :row (supply-next-row supply))
    (incf (supply-next-row supply))))

(fn constraint= (a b) (-> (constraint constraint) boolean)
  "Check if the two given constraints (`a' and `b') are equivalent."
  (or (equal a b)
      (and (member (first a) '(:type= :row=))
           (eq (first a) (first b))
           (equal (second a) (third b))
           (equal (third a) (second b)))))

(fn term-text (term) (-> (term) string)
  "Stringify the given `term'."
  (etypecase term
    ;; term : value-type
    (atomic-type
     (case term
       (:bool "Bool")
       (:int "Int")
       (:atom "Atom")
       (:addition "Primitive(+)")
       (:subtraction "Primitive(-)")
       (:eq "Primitive(eq)")
       ))
    (type-variable
     (format nil "T~D" (second term)))
    (closure-type
     (format nil "Closure(~A -- ~A)" (term-text (second term))
             (term-text (third term))))
    (recursive-closure-type
     (format nil "Rec(~A: ~A -- ~A)"
             (term-text (second term))
             (term-text (third term))
             (term-text (fourth term))))
    (effect-scheme
     (destructuring-bind (variables input output constraints) (cdr term)
       (format nil "~@[Forall(~{~A~^ ~}). ~]Closure(~A -- ~A)~@[ where ~{~A~^, ~}~]"
               (mapcar #'term-text variables) (term-text input)
               (term-text output) (mapcar #'term-text constraints))))
    (alternatives-type
     (format nil "Alternatives(~{~A~^ ~})"
             (mapcar #'term-text (cdr term))))
    ;; term : row
    ((eql :empty) "()")
    (row-variable (format nil "R~D" (second term)))
    (row-cons (format nil "~A ~A" (term-text (second term))
                      (term-text (third term))))
    ;; term : constraint
    ((or type-constraint row-constraint)
     (format nil "~A = ~A" (term-text (second term))
             (term-text (third term))))
    (call-constraint
     (format nil "CallEffect(~{~A~^, ~})" (mapcar #'term-text (cdr term))))
    (join-constraint
     (format nil "JoinRows(~A, ~A -> ~A)" (term-text (second term))
             (term-text (third term)) (term-text (fourth term))))))

(fn generalise-effect (analysis boundary) (-> (analysis supply) effect-scheme)
  "Given the `analysis' of some closure body, generalise it into an `effect-scheme'.

This is done via free-variable analysis on the `analysis-input',
`analysis-output', and `analysis-constraints' of the given `analysis'."
  (let ((variables nil)
        (input (analysis-input analysis))
        (output (analysis-output analysis))
        (constraints (analysis-constraints analysis)))
    ;; Captures refer to variables allocated before this body.
    (labels ((visit (term bound)
               (typecase term
                 (inference-variable
                  ;; Collect this inference variable if it was allocated in this
                  ;; body and is free at this occurence.
                  (let ((start (if (eq (first term) :type)
                                   (supply-next-type boundary)
                                   (supply-next-row boundary))))
                    (when (and (>= (second term) start)
                               (not (member term bound :test #'equal)))
                      (pushnew term variables :test #'equal))))
                 (effect-scheme
                  ;; For effect schemes, recur into the defined call effect with
                  ;; the quantified variables added to the already bound
                  ;; variables.
                  (destructuring-bind (tag quantified in out obligations) term
                    (declare (ignore tag))
                    (visit-effect in out obligations (append quantified bound))))
                 (cons
                  ;; For any other type, simply visit each payload field.
                  (dolist (argument (rest term))
                    (visit argument bound)))))
             (visit-effect (in out obligations bound)
               (visit in bound)
               (visit out bound)
               (dolist (obligation obligations)
                 (visit obligation bound))))
      (visit-effect input output constraints nil))
    (list :forall (nreverse variables) input output constraints)))

(fn instantiate-effect (scheme supply)
    (-> (effect-scheme supply) (values row row (list+ constraint)))
  "Given an `effect-scheme', instantiate it into a rigid call effect with no
quantified variables.

Essentially for each quantified variable construct a rigid variable and
substitute that in the `effect-scheme's input/output rows and constraints."
  (destructuring-bind (tag variables input output constraints) scheme
    (declare (ignore tag))
    (let ((substitutions
            (loop :for variable :in variables
                  :collect (cons variable
                                (if (typep variable 'type-variable)
                                    (fresh-type supply)
                                    (fresh-row supply))))))
      (values (sublis substitutions input :test #'equal)
              (sublis substitutions output :test #'equal)
              (sublis substitutions constraints :test #'equal)))))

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
    (tuple (eql :push-data) (or integer string))
    (tuple (eql :call-addition))
    (tuple (eql :call-subtraction))
    (tuple (eql :call-eq))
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

(fn join-rows (left right)
    (-> (row row) (or null row))
  "Join two rows, retaining alternatives at differing heads.
Return nil when the available rows do not determine their relative heights."
  (cond
    ((equal left right) left)
    ((and (typep left 'row-cons) (typep right 'row-cons))
     (dlet* (((left-tag left-head left-tail) left)
             ((right-tag right-head right-tail) right))
       (let ((tail (join-rows left-tail right-tail)))
         (when tail
           (let ((head (if (equal left-head right-head)
                           left-head
                           ;; construct flat alternative types.
                           (cons :alternatives
                                 (labels ((members (type)
                                            (if (typep type 'alternatives-type)
                                                (mapcan #'members (rest type))
                                                (list type))))
                                   (remove-duplicates (append (members left-head)
                                                              (members right-head))
                                                      :test #'equal :from-end t)))))))
           (row-cons head tail)))))
    ((and (typep left 'row-variable) (not (row-occurs-p left right))) nil)
    ((and (typep right 'row-variable) (not (row-occurs-p right left))) nil)
    (t (contradiction "Branch rows have different heights: ~A and ~A"
                      (term-text left) (term-text right)))))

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
       ;; Pushing any raw data is just [∀ρ. ρ → T ρ].
       (push-type (etypecase (first args)
                    (integer :int)
                    (string :atom))
                  analysis))
      (:call-addition (constrain-call :addition analysis))
      (:call-subtraction (constrain-call :subtraction analysis))
      (:call-eq (constrain-call :eq analysis))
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

;;; Constraint solving

(define-condition contradiction (error)
  ((description :initarg :description :reader contradiction-description
                :type string)))

(define-condition solver-limit (simple-error) ())

(defconstant *call-obligation-depth-limit* 64)

(fn contradiction (control &rest arguments) (-> (string &rest t) nil)
  "Create a `contradiction' error."
  (error 'contradiction :description (apply #'format nil control arguments)))

(fn resolve-row (row bindings)
    (-> (row hash-table) row)
  "Fully resolve a given `row', following equivalences in `bindings'."
  (etypecase row
    ((eql :empty) row)
    (row-variable
     (let ((binding (gethash (second row) bindings)))
       (if binding
           (resolve-row binding bindings)
           row)))
    (row-cons
     (destructuring-bind (tag head tail) row
       (declare (ignore tag))
       (row-cons head (resolve-row tail bindings))))))

(fn row-occurs-p (variable row)
    (-> (row-variable row) boolean)
  "Check if the given `row-variable' is a component of `row'."
  (or (equal variable row)
      (and (typep row 'row-cons) (row-occurs-p variable (third row)))))

(fn solve-rows (constraints)
    (-> ((list+ constraint)) (values (list+ constraint) hash-table))
  "Attempt to produce a solution `hash-table' from the sequence of `constraint's
provided, associating `row-variable's to their reduced and completely solved
form, found by traversing the `row-constraint's present.

Reports `contradiction' for any failures during solving."
  (let ((bindings (make-hash-table)))
    (flet ((bind-row (variable row)
             ;; Error if this establishes a recursive row.
             (when (row-occurs-p variable row)
               (contradiction "Recursive row: ~A = ~A"
                              (term-text variable) (term-text row)))
             ;; Otherwise establish the binding.
             (setf (gethash (second variable) bindings) row))
           (row-equation-p (constraint)
             (typep constraint 'row-constraint)))
      (loop
        :with pending := (remove-if-not #'row-equation-p constraints)
        :while pending
        :for (tag left-row right-row) := (pop pending)
        :for (left right)             := (mapcar ($<< (resolve-row bindings)) (list left-row right-row))
        :for rows                     := (list left right)
        ;; We want to establish that `(= left right)'.  Ideally these would be
        ;; `equal', but otherwise we should check their types further.
        :if (not (equal left right)) :do
          (typecase (list left right)
            ((tuple row-variable t)
             (bind-row left right))
            ((tuple t row-variable)
             (bind-row right left))
            ((tuple row-cons row-cons)
             (dlet* ((((head-left tail-left) (head-right tail-right))
                      (mapcar #'cdr (list left right)))
                     (type-eq (list :type= head-left head-right))
                     (row-eq (list :row= tail-left tail-right)))
               ;; Append the `type-constraint' on the heads to `constraints' if
               ;; it's non-trivial and unique.
               (unless (or (equal head-left head-right)
                           (member type-eq constraints :test #'constraint=))
                 (setf constraints (cons type-eq constraints)))
               ;; Append the `row-constraint' on the tails to both `constraints'
               ;; and `pending' if it's non-trivial and unique.
               (unless (or (equal tail-left tail-right)
                           (member row-eq constraints :test #'constraint=))
                 (setf constraints (cons row-eq constraints))
                 (setf pending (cons row-eq pending)))))
            (otherwise
             (contradiction "Stack-height contradiction: ~A = ~A"
                            (term-text left) (term-text right))))))
    (values constraints bindings)))

(fn type-rank (type) (-> (value-type) (integer 0))
  (position (if (consp type) (first type) type)
            '(:type :bool :int :atom :addition :subtraction :eq
              :closure :forall :recursive :alternatives)))

(fn sorted-keys (table) (-> (hash-table) (list+ (integer 0)))
  (loop :for key :being :the :hash-keys :of table
        :collect key :into keys
        :finally (return (sort keys #'<))))

(fn solve-types (constraints) (-> ((list+ constraint)) hash-table)
  "Attempt to produce a solution `hash-table' from the sequence of `constraints'
provided, associating `type-variable's to their reduced and completely solved
form, found by traversing the `type-constraint's present.

Reports `contradiction' for any failures during solving."
  ;; Type equations form an undirected graph. A component has at most one concrete type.
  (let ((edges (make-hash-table :test 'equal))
        (variables (make-hash-table))
        (bindings (make-hash-table)))
    ;; Establish the type `variables' present within the set of constraints,
    ;; connecting them together in `edges'.
    (loop :for (tag left right) :in constraints
          :when (eq tag :type=) :do
            (push right (gethash left edges))
            (push left (gethash right edges))
            (dolist (type (list left right))
              (when (typep type 'type-variable)
                (setf (gethash (second type) variables) type))))
    ;; Iterate through variables 1-at-a-time and construct adequate `bindings'
    ;; for them.
    (loop :for id :in (sorted-keys variables)
          :unless (gethash id bindings) :do
            (loop
              ;; Traverse the connected edges of `id', separating out those that
              ;; are `type-variable's vs actual "concrete" types.
              :with aliases := nil
              :with concrete := nil

              ;; Classic DFS setup
              :with seen := (make-hash-table :test 'equal)
              :with pending := (list (gethash id variables))
              :while pending
              :for type := (pop pending)
              :unless (gethash type seen) :do
                (setf (gethash type seen) t)
                ;; Sort this unique `type' into one of the categories
                (if (typep type 'type-variable)
                    (push (second type) aliases)
                    (push type concrete))
                (setf pending (append (gethash type edges) pending))
              :finally
              (progn
                ;; Multiple differing concrete types are a contradiction.
                (when (rest concrete)
                  (contradiction "Type contradiction: [~{~A~^,~}]"
                                 (mapcar #'term-text (stable-sort concrete #'< :key #'type-rank))))
                ;; Update all the aliases with this concrete type by binding
                ;; them to the best candidate solution.  This caches the
                ;; solution across the entire equivalence class.
                (let ((representative (or (first concrete) (gethash id variables))))
                  (dolist (alias aliases)
                    (setf (gethash alias bindings) representative))))))
    ;; After solving, run through all type constraints and ensure there are no
    ;; equalities between differing concrete types (may not be caught by the
    ;; graph traversal).
    (loop
      :for (tag left right) :in (remove-if-not ($<< (typep 'type-constraint)) constraints)
      :when (not (or (typep left 'type-variable)
                     (typep right 'type-variable)
                     (equal left right)))
        :do (contradiction "Type contradiction: ~A = ~A"
                           (term-text left) (term-text right)))
    bindings))

(fn normalise-type (type bindings) (-> (value-type hash-table) value-type)
  "Normalise the given `type' to the representative within its equivalence class
via `bindings'."
  (if (typep type 'type-variable)
      (gethash (second type) bindings type)
      type))

(fn normalise-row (row b-rows b-types) (-> (row hash-table hash-table) row)
  "Normalise the given `row' using the solution from `solve-rows' (`b-rows') and
`solve-types' (`b-types'), resolving row subsitutions and normalising each stack
item's type (see `normalise-type')."
  (labels ((normalise-heads (row)
             (etypecase row
               (row-cons
                (row-cons (normalise-type (second row) b-types)
                          (normalise-heads (third row))))
               ((or row-variable (eql :empty))
                ;; Any `row-variable' present must be unbound due to
                ;; `resolve-row', so happy to return it.
                row))))
    (normalise-heads (resolve-row row b-rows))))

(fn dispatch (target before after supply)
    (-> (value-type row row supply) (list+ constraint))
  "Translate CallEffect(target, before, after), where `target' is a fully resolved
`value-type', into simpler row constraints for the solver to verify."
  (etypecase target
    ;; addition, subtraction :: ∀ ρ . [int int ρ -> int ρ]
    ((or (eql :addition) (eql :subtraction))
     (dispatch '(:forall ((:row 0))
                 (:cons :int (:cons :int (:row 0)))
                 (:cons :int (:row 0))
                 nil)
               before after supply))
    ;; eq :: ∀ ρ, T, U . [T U ρ → Bool ρ]
    ((eql :eq)
     (dispatch '(:forall ((:row 0) (:type 0) (:type 1))
                 (:cons (:type 0) (:cons (:type 1) (:row 0)))
                 (:cons :bool (:row 0))
                 nil)
               before after supply))
    ;; Any other `atomic-type' can only be presumed to push itself onto the
    ;; stack - hence the `row-cons'.
    (atomic-type
     (list (list :row= after (row-cons target before))))
    ;; Any `type-variable' must leave its call-effect pending.
    (type-variable
     (list (list :call-effect target before after)))
    ;; Relate the closure's effect to the call effect.
    (closure-type
     (list (list :row= before (second target))
           (list :row= after (third target))))
    (recursive-closure-type
     (list (list :row= before (third target))
           (list :row= after (fourth target))))
    ;; Instantiate the effect-scheme to get fresh row variables and constraints,
    ;; then relate the instantiated effect to the call effect.
    (effect-scheme
     (multiple-value-bind (input output constraints) (instantiate-effect target supply)
       (list* (list :row= before input)
              (list :row= after output) constraints)))
    ;; Collect all constraints related to dispatching on the alternate types.
    (alternatives-type
     (loop :for option :in (rest target)
           :append (dispatch option before after supply)))))

(fn solve (analysis)
    (-> (analysis) (values (list+ constraint) hash-table hash-table
                           (list+ obligation)))
  ;; Check contradictions in each definition before discharging its obligations
  ;; at use sites.
  (dolist (child (analysis-closure-bodies analysis))
    (solve child))
  ;; Each discharged obligation can resolve types or rows for another.
  (loop
    ;; Construct a new `supply' and extract the `constraints' of the analysis.
    :with supply      := (->> analysis analysis-supply copy-supply)
    :with constraints := (analysis-constraints analysis)
    ;; Hashmap for tracking depth of obligation resolution.
    :with depths      := (make-hash-table)
    :with obligations := (remove-if-not ($<< (typep 'obligation)) constraints)

    ;; We need to `solve-row's to `solve-type's, which will allow us to actually
    ;; normalise stuff.
    :for (derived rows) := (multiple-value-list (solve-rows constraints))
    :for types := (solve-types derived)
    ;; Find a `call-constraint' in obligations which has a resolved target.
    :for ready := (find-if
                   (lambda (x)
                     (and (typep x 'call-constraint)
                          (not (typep (normalise-type (second x) types)
                                      'type-variable))))
                   obligations)
    ;; If there isn't a `ready', find a `join-constraint' in obligations which
    ;; can actually be joined right now.
    :for join-work :=
                   (unless ready
                     (loop :for obligation :in obligations
                           :when (typep obligation 'join-constraint) :do
                             (let ((joined (join-rows
                                            (normalise-row (second obligation) rows types)
                                            (normalise-row (third obligation) rows types))))
                               (when joined
                                 (return (list obligation joined))))))
    :unless (or ready join-work)
      ;; If we can't find obligations of either type, we're done.
      :return (values derived rows types obligations)
    :if ready :do
      ;; Normalise the target type and attempt to `dispatch' on it, producing
      ;; new constraints.
      (dlet* (((tag target before after) ready)
              (depth (gethash ready depths 0))
              ;; Get the new constraints from dispatching on the target.
              (new (remove-if
                    ($<< (member derived :test #'constraint=))
                    (dispatch (normalise-type target types) before after supply)))
              ;; Find the constraints within `new' which are `call-constraint's.
              (calls (remove-if-not ($<< (typep 'call-constraint)) new))
              (new-obligations (remove-if-not ($<< (typep 'obligation)) new)))
        ;; Error out if the depth of new call constraint obligations are beyond
        ;; our limit.
        (when (and calls (>= depth *call-obligation-depth-limit*))
          (error 'solver-limit
                 :format-control "Call obligations exceeded depth ~D."
                 :format-arguments (list *call-obligation-depth-limit*)))
        ;; Track call depth for each new call constraint.
        (mapc ($<< (gethash depths) (setf (1+ depth))) calls)
        (setf constraints (append new derived)
              obligations (append new-obligations
                                  (remove ready obligations :test #'constraint=))))
    :else :do
      ;; Add the row constraint between the join and the initial obligation, and
      ;; remove the obligation.
      (destructuring-bind (ready-join joined) join-work
        (setf constraints (cons (list :row= (fourth ready-join) joined) derived)
              obligations (remove ready-join obligations :test #'constraint=)))))

;;; Trace

(fn print-body (body) (-> (body) null)
  "Print a `body' of code."
  (destructuring-bind (locals slots entry) body
    (format t "  Body[#locals=~a~@[, slots=~A~]]:~%" locals slots)
    (when slots
      (format t "    Slots: ~A~%" slots))
    (loop
      :with blocks := (list entry)
      :for block-id :from 0
      :for b := (pop blocks)
      :while b
      :do
        (destructuring-bind (insts terminator) b
          (format t "    Block[~a]:~%" block-id)
          (loop
            :for inst-id :from 0
            :for inst :in insts
            :do (format t "      [~a]: ~A~%" inst-id inst))
          (format t "      Terminator: ~A~%" terminator)
          (etypecase terminator
            ;; No new blocks to discover
            ((eql :end))
            (terminator-jump
             (setf blocks (append blocks (list (second terminator)))))
            (terminator-branch
             (setf blocks (append blocks (cdr terminator)))))))))

(fn print-section (heading lines) (-> (string (list+ string)) null)
  "Print some section with a `heading' and a sequence of `lines'."
  (when lines
    (format t "  ~A:~%~{    ~A~%~}" heading lines)))

(fn print-analysis (name analysis &optional body)
    (-> (string analysis &optional body) null)
  "Print the complete `analysis' from analysing `body' with `name'."
  (format t "~A:~%" name)
  (when body
    (print-body body))
  (let ((old (analysis-constraints analysis)))
    (handler-case
        (multiple-value-bind (constraints rows types pending) (solve analysis)
          (flet ((show-row (row) (term-text (normalise-row row rows types))))
            (format t "  ~A: ~A -- ~A~%"
                    (if pending "Pending Effect" "Effect")
                    (show-row (analysis-input analysis))
                    (show-row (analysis-output analysis)))
            (print-section "Row substitutions"
                           (loop :for id :in (sorted-keys rows)
                                 :collect (format nil "R~D = ~A" id
                                                  (show-row (gethash id rows)))))
            (print-section "Type substitutions"
                           (loop :for id :in (sorted-keys types)
                                 :for type := (gethash id types)
                                 :unless (equal type (list :type id))
                                   :collect (format nil "T~D = ~A" id (term-text type))))
            (print-section "Derived constraints"
                           (mapcar #'term-text (ldiff constraints old)))
            (print-section "Pending obligations" (mapcar #'term-text pending))))
      (contradiction (failure)
        (format t "  Failure: ~A~%" (contradiction-description failure)))
      (solver-limit (limit)
        (format t "  Solver limit: ~A~%" limit)))
    (print-section "Raw constraints" (mapcar #'term-text old)))
  (terpri))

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
                                       (((:call-addition)) :end)))))
           (straight-body 1 `((:make-closure ,child) (:bind 0) (:call :local 0)))))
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
                                   (:load :local 1)
                                   (:push-data 1)
                                   (:call-subtraction)
                                   (:call :local 0)
                                   (:call-addition))
                                  :end))))
                            (:bind 0)
                            (:push-data 10)
                            (:call :local 0)))))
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
                    ("Deferred join through a closure" (:bool :int :int) (:int))))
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

(fn main () (-> () null)
  (check-terminator-cases)
  (dolist (case *body-cases*)
    (destructuring-bind (name body) case
      (print-analysis name (constrain-body body) body)))
  (dolist (case *direct-cases*)
    (destructuring-bind (name analysis) case
      (print-analysis name analysis))))

(main)
