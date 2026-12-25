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

(deftype primitive ()
  "Some primitive available in rForsp."
  '(member :addition :subtraction :eq :vmake :vpush))

(deftype atomic-type ()
  "Some atomic type."
  '(or primitive (member :bool :int :atom :vector)))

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

(deftype argument-constraint ()
  "The first parameter of a recursive closure must accept the actual value."
  '(tuple (eql :accepts) value-type value-type))

(deftype obligation ()
  '(or call-constraint join-constraint argument-constraint))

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

(fn indent-lines (text spaces) (-> (string (integer 0)) string)
  "Indent every line of TEXT by SPACES."
  (with-output-to-string (output)
    (with-input-from-string (input text)
      (loop :for line := (read-line input nil)
            :for first := t :then nil
            :while line :do
              (unless first (terpri output))
              (format output "~V@T~A" spaces line)))))

(fn term-group-text (name parts separator) (-> (string (list+ string) string) string)
  "Lay out a parenthesized group of terms."
  (let ((multiline (some ($>> (find #\Newline)) parts)))
    (with-output-to-string (output)
      (format output "~A(" name)
      (when multiline (fresh-line output))
      (loop :for (part . remaining) :on parts :do
        (write-string (if multiline (indent-lines part 2) part) output)
        (when remaining
          (write-string separator output)
          (if multiline (terpri output) (write-char #\Space output))))
      (when multiline (terpri output))
      (write-char #\) output))))

(fn term-text (term &optional closure-alias)
    (-> (term &optional (or null function)) string)
  "Stringify TERM, optionally naming closures encountered in a row."
  (when (and closure-alias
             (typep term '(or closure-type recursive-closure-type effect-scheme)))
    (return-from term-text (funcall closure-alias term)))
  (etypecase term
    ;; term : value-type
    (atomic-type
     (case term
       (:bool "Bool")
       (:int "Int")
       (:atom "Atom")
       (:vector "Vector")
       (:addition "Primitive(+)")
       (:subtraction "Primitive(-)")
       (:eq "Primitive(eq)")
       (:vmake "Primitive(vmake)")
       (:vpush "Primitive(vpush)")))
    (type-variable
     (format nil "T~D" (second term)))
    (closure-type
     (term-group-text "Closure" (mapcar #'term-text (cdr term)) " --"))
    (recursive-closure-type
     (term-group-text "Rec"
                      (list (format nil "~A: ~A" (term-text (second term))
                                    (term-text (third term)))
                            (term-text (fourth term)))
                      " --"))
    (effect-scheme
     (destructuring-bind (variables input output constraints) (cdr term)
       (format nil "~@[∀(~{~A~^ ~}). ~]~A~@[ where {~%~{~A~^~%~}~%}~]"
               (mapcar #'term-text variables)
               (term-group-text "Closure" (mapcar #'term-text (list input output))
                                " --")
               (loop :for constraint :in constraints
                     :collect (indent-lines (term-text constraint) 4)))))
    (alternatives-type
     (term-group-text "Alternatives"
                      (mapcar (lambda (member) (term-text member closure-alias))
                              (cdr term))
                      ""))
    ;; term : row
    ((eql :empty) "()")
    (row-variable (format nil "R~D" (second term)))
    (row-cons (format nil "~A ~A" (term-text (second term) closure-alias)
                      (term-text (third term) closure-alias)))
    ;; term : constraint
    ((or type-constraint row-constraint)
     (format nil "~A = ~A" (term-text (second term))
             (term-text (third term))))
    (call-constraint
     (term-group-text "CallEffect" (mapcar #'term-text (cdr term)) ","))
    (argument-constraint
     (term-group-text "Accepts" (mapcar #'term-text (cdr term)) ","))
    (join-constraint
     (term-group-text "JoinRows"
                      (list
                       (term-group-text "" (list (term-text (second term))
                                                 (term-text (third term)))
                                        ",")
                       (term-text (fourth term)))
                      " ~="))))

(fn effect-local-p (term boundary) (-> (term supply) boolean)
  "Check whether TERM is a variable allocated within this effect."
  (typecase term
    (type-variable (>= (second term) (supply-next-type boundary)))
    (row-variable (>= (second term) (supply-next-row boundary)))
    (t nil)))

(fn rewrite-effect-variable (term variable rewrite)
    (-> (term inference-variable function) term)
  "Apply REWRITE to free occurrences of VARIABLE in TERM."
  (labels ((visit (term)
             (cond
               ((equal term variable) (funcall rewrite term))
               ((atom term) term)
               ((eq (first term) :forall)
                (if (member variable (second term) :test #'equal)
                    term
                    (destructuring-bind (tag variables input output constraints) term
                      (list tag variables (visit input) (visit output)
                            (mapcar #'visit constraints)))))
               (t (cons (first term) (mapcar #'visit (rest term)))))))
    (visit term)))

(fn simplify-effect (analysis boundary)
    (-> (analysis supply) (values row row (list+ constraint)))
  "Eliminate closure-local equalities before exporting an effect."
  (let ((input (analysis-input analysis))
        (output (analysis-output analysis))
        (pending (analysis-constraints analysis))
        (residual nil))
    (labels ((eliminable-p (variable replacement)
               (and (effect-local-p variable boundary)
                    (block occurs-check
                      (rewrite-effect-variable
                       replacement variable
                       (lambda (term)
                         (declare (ignore term))
                         (return-from occurs-check nil)))
                      t)))
             (eliminate (variable replacement)
               (flet ((substitute-local (term)
                        (rewrite-effect-variable term variable
                                                 (constantly replacement))))
                 (setf input (substitute-local input)
                       output (substitute-local output)
                       pending (mapcar #'substitute-local (nreconc residual pending))
                       residual nil))))
      (loop :while pending
            :for constraint := (pop pending)
            :for (tag left right) := constraint :do
              (cond
                ((not (member tag '(:row= :type=))) (push constraint residual))
                ((equal left right))
                ((eliminable-p left right) (eliminate left right))
                ((eliminable-p right left) (eliminate right left))
                ((and (typep left 'row-cons) (typep right 'row-cons))
                 (push (list :row= (third left) (third right)) pending)
                 (push (list :type= (second left) (second right)) pending))
                (t (push constraint residual)))))
    (values input output (nreverse residual))))

(fn generalise-effect (analysis boundary) (-> (analysis supply) effect-scheme)
  "Simplify the effect of ANALYSIS and quantify its free closure-local variables."
  (multiple-value-bind (input output constraints) (simplify-effect analysis boundary)
    (let ((variables nil))
      (labels ((visit (term bound)
                 (typecase term
                   (inference-variable
                    (when (and (effect-local-p term boundary)
                               (not (member term bound :test #'equal)))
                      (pushnew term variables :test #'equal)))
                   (effect-scheme
                    (destructuring-bind (tag quantified in out obligations) term
                      (declare (ignore tag))
                      (visit-effect in out obligations (append quantified bound))))
                   (cons
                    (dolist (argument (rest term))
                      (visit argument bound)))))
               (visit-effect (in out obligations bound)
                 (visit in bound)
                 (visit out bound)
                 (dolist (obligation obligations)
                   (visit obligation bound))))
        (visit-effect input output constraints nil))
      (list :forall (nreverse variables) input output constraints))))

(fn instantiate-effect (scheme supply)
    (-> (effect-scheme supply) (values row row (list+ constraint)))
  "Given an `effect-scheme', instantiate it into a rigid call effect represented by
the two rows returned, along with a list of constraints.

For each quantified variable construct a rigid variable and substitute that in
the `effect-scheme's input row, output row, and constraints."
  (destructuring-bind (tag variables input output constraints) scheme
    (declare (ignore tag))
    (let ((substitutions
            (loop :for variable :in variables
                  :if (typep variable 'type-variable)
                    :collect (->> supply fresh-type (cons variable))
                  :else
                    :collect (->> supply fresh-row (cons variable)))))
      (values (sublis substitutions input :test #'equal)
              (sublis substitutions output :test #'equal)
              (sublis substitutions constraints :test #'equal)))))
