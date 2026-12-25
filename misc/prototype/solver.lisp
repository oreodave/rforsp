(in-package #:rfst-prototype)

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

(fn join-types (left right) (-> (value-type value-type) value-type)
  "Join alternatives in first occurrence order."
  (labels ((members (type)
             (if (typep type 'alternatives-type)
                 (mapcan #'members (rest type))
                 (list type))))
    (if (equal left right)
        left
        (cons :alternatives
              (remove-duplicates (append (members left) (members right))
                                 :test #'equal :from-end t)))))

(fn join-rows (left right)
    (-> (row row) (or null row))
  "Join two rows, retaining alternatives at differing heads.
Return nil when the available rows do not determine their relative heights."
  (cond
    ((equal left right) left)
    ((and (typep left 'row-cons) (typep right 'row-cons))
     (dlet* (((left-tag left-head left-tail) left)
             ((right-tag right-head right-tail) right)
             (tail (join-rows left-tail right-tail)))
       (when tail
         (row-cons (join-types left-head right-head) tail))))
    ((and (typep left 'row-variable) (not (row-occurs-p left right))) nil)
    ((and (typep right 'row-variable) (not (row-occurs-p right left))) nil)
    (t (contradiction "Branch rows have different heights: ~A and ~A"
                      (term-text left) (term-text right)))))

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
            '(:type :bool :int :atom :vector :addition :subtraction :eq :vmake :vpush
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
                (let ((representative (or (first concrete)
                                          (gethash id variables))))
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

(fn resolved-row-mentions-p (row variable rows types)
    (-> (row row-variable hash-table hash-table) boolean)
  "Check for a free occurrence of VARIABLE through solved substitutions."
  (let ((visited (make-hash-table :test #'equal)))
    (labels ((visit (term scope)
               (when (consp term)
                 (case (first term)
                   ((:type :row)
                    (unless (member term scope :test #'equal)
                      (or (equal term variable)
                          (let ((key (cons term scope)))
                            (unless (gethash key visited)
                              (setf (gethash key visited) t)
                              (let* ((table (if (eq (first term) :row) rows types))
                                     (binding (gethash (second term) table)))
                                (and binding (visit binding scope))))))))
                   (:forall
                    (destructuring-bind (tag variables input output constraints) term
                      (declare (ignore tag))
                      (let ((inner (reduce (lambda (bound binder)
                                             (adjoin binder bound :test #'equal))
                                           variables :initial-value scope)))
                        (or (visit input inner)
                            (visit output inner)
                            (some (lambda (constraint) (visit constraint inner))
                                  constraints)))))
                   (otherwise
                    (some (lambda (part) (visit part scope)) (rest term)))))))
      (visit row nil))))

(fn recursive-join-seed (obligations rows types input)
    (-> ((list+ obligation) hash-table hash-table row) (or null row-constraint))
  "Find a least candidate for a result that only feeds back into its own joins."
  ;; Pending calls can still impose row equalities.
  (when (some (lambda (obligation) (not (typep obligation 'join-constraint))) obligations)
    (return-from recursive-join-seed nil))
  (let ((anchor (normalise-row input rows types)))
    (loop :while (typep anchor 'row-cons) :do (setf anchor (third anchor)))
    (labels ((peel (obligation)
               (let ((original (mapcar ($<< (normalise-row rows types))
                                       (rest obligation))))
                 (destructuring-bind (left right result) original
                   (loop :while (and (typep left 'row-cons)
                                     (typep right 'row-cons)
                                     (typep result 'row-cons)
                                     (equal (second left) (second right))
                                     (equal (second right) (second result)))
                         :do (setf left (third left)
                                   right (third right)
                                   result (third result)))
                   (list result left right original))))
             (mentions-p (row variable)
               (resolved-row-mentions-p row variable rows types))
             (candidate (variable joins)
               (let ((combined nil))
                 (dolist (join joins combined)
                   (destructuring-bind (result left right original) join
                     (if (equal result variable)
                         (let ((lower (cond ((equal left result) right)
                                            ((equal right result) left)))
                               (original-lower (if (equal left result)
                                                   (second original)
                                                   (first original))))
                           ;; Only a peeled input tail can seed a bare variable.
                           (unless (and lower
                                        (or (not (typep lower 'row-variable))
                                            (and (typep (third original) 'row-cons)
                                                 (equal lower anchor)))
                                        (not (mentions-p original-lower variable)))
                             (return-from candidate nil))
                           (setf combined (if combined (join-rows combined lower) lower))
                           (unless combined (return-from candidate nil)))
                         (when (some (lambda (row) (mentions-p row variable)) original)
                           (return-from candidate nil))))))))
      (let ((joins (mapcar #'peel obligations)))
        (dolist (result (remove-duplicates (mapcar #'first joins) :test #'equal))
          (when (typep result 'row-variable)
            (let ((row (candidate result joins)))
              (when row (return (list :row= result row))))))))))

(fn recursive-argument-work (obligations types)
    (-> ((list+ obligation) hash-table) list)
  "Check incoming values together before choosing a recursive parameter type."
  (let ((arguments (remove-if-not (lambda (item) (typep item 'argument-constraint))
                                  obligations)))
    (dolist (argument arguments)
      (let* ((formal (normalise-type (second argument) types))
             (group (remove-if-not (lambda (item)
                                     (equal formal (normalise-type (second item) types)))
                                   arguments))
             (actuals (remove-duplicates
                       (mapcar (lambda (item) (normalise-type (third item) types)) group)
                       :test #'equal :from-end t)))
        (unless (some (lambda (actual) (typep actual 'type-variable)) actuals)
          (if (typep formal 'type-variable)
              (return (list group (list :type= formal (reduce #'join-types actuals))))
              (progn
                (dolist (actual actuals)
                  (unless (equal (join-types formal actual) formal)
                    (contradiction "Recursive argument ~A is outside ~A"
                                   (term-text actual) (term-text formal))))
                (return (list group nil)))))))))

(fn dispatch (target before after supply rows types obligations)
    (-> (value-type row row supply hash-table hash-table (list+ obligation)) (list+ constraint))
  "Translate CallEffect(target, before, after), where `target' is a fully resolved
`value-type', into simpler row constraints for the solver to verify."
  (etypecase target
    ;; addition, subtraction :: ∀ ρ . [int int ρ -> int ρ]
    ((or (eql :addition) (eql :subtraction))
     (dispatch '(:forall ((:row 0))
                 (:cons :int (:cons :int (:row 0)))
                 (:cons :int (:row 0))
                 nil)
               before after supply rows types obligations))
    ;; eq :: ∀ ρ, T, U . [T U ρ → Bool ρ]
    ((eql :eq)
     (dispatch '(:forall ((:row 0) (:type 0) (:type 1))
                 (:cons (:type 0) (:cons (:type 1) (:row 0)))
                 (:cons :bool (:row 0))
                 nil)
               before after supply rows types obligations))
    ((eql :vmake)
     (dispatch '(:forall ((:row 0))
                 (:cons :int (:row 0))
                 (:cons :vector (:row 0))
                 nil)
               before after supply rows types obligations))
    ((eql :vpush)
     (dispatch '(:forall ((:row 0) (:type 0))
                 (:cons (:type 0) (:cons :vector (:row 0)))
                 (:cons :vector (:row 0))
                 nil)
               before after supply rows types obligations))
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
     (let* ((input (resolve-row (third target) rows))
            (head (when (typep input 'row-cons)
                    (normalise-type (second input) types))))
       ;; Only a parameter used as a call target needs mixed dispatch.
       (if (or (typep head 'alternatives-type)
               (and (typep head 'type-variable)
                    (some (lambda (item)
                            (and (typep item 'call-constraint)
                                 (equal head (normalise-type (second item) types))))
                          obligations)))
           (let ((actual (fresh-type supply)))
             (list (list :row= before (row-cons actual (third input)))
                   (list :accepts (second input) actual)
                   (list :row= after (fourth target))))
           (list (list :row= before input)
                 (list :row= after (fourth target))))))
    ;; Instantiate the effect-scheme to get fresh row variables and constraints,
    ;; then relate the instantiated effect to the call effect.
    (effect-scheme
     (multiple-value-bind (input output constraints) (instantiate-effect target supply)
       (list* (list :row= before input)
              (list :row= after output) constraints)))
    ;; Collect all constraints related to dispatching on the alternate types.
    (alternatives-type
     (loop :for option :in (rest target)
           :append (dispatch option before after supply rows types obligations)))))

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
                             (destructuring-bind (left right result)
                                 (mapcar ($<< (normalise-row rows types)) (rest obligation))
                               ;; A result arm already covers the other if joining adds nothing.
                               (let ((joined (if (and (equal right result)
                                                      (equal (join-rows right left) result))
                                                 result
                                                 (join-rows left right))))
                                 (when joined (return (list obligation joined)))))))
    :for argument-work := (unless (or ready join-work)
                            (recursive-argument-work obligations types))
    :for recursive-seed := (unless (or ready join-work argument-work)
                             (recursive-join-seed obligations rows types (analysis-input analysis)))
    ;; Infer a recursive row bound only after ordinary work stalls.
    :unless (or ready join-work argument-work recursive-seed)
      :return (values derived rows types obligations)
    :if ready :do
      ;; Normalise the target type and attempt to `dispatch' on it, producing
      ;; new constraints.
      (dlet* (((tag target before after) ready)
              (depth (gethash ready depths 0))
              ;; Get the new constraints from dispatching on the target.
              (new (remove-if
                    ($<< (member derived :test #'constraint=))
                    (dispatch (normalise-type target types) before after supply rows types obligations)))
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
      (cond
        (argument-work
         (destructuring-bind (group equation) argument-work
           (setf constraints (if equation (cons equation derived) derived)
                 obligations (remove-if (lambda (item) (member item group :test #'equal))
                                        obligations))))
        (recursive-seed (setf constraints (cons recursive-seed derived)))
        (t
          (destructuring-bind (ready-join joined) join-work
            (setf constraints (cons (list :row= (fourth ready-join) joined) derived)
                  obligations (remove ready-join obligations :test #'constraint=)))))))
