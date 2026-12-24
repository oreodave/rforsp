(in-package #:rfst-prototype)

;;; Trace

(fn normalise-trace-term (term rows types) (-> (term hash-table hash-table) term)
  "Apply solved substitutions throughout a displayed term."
  (labels ((visit (term blocked)
             (typecase term
               (inference-variable
                ;; Keep quantified variables and stop recursive substitutions.
                (let* ((table (if (typep term 'row-variable) rows types))
                       (binding (gethash (second term) table)))
                  (if (or (null binding) (equal term binding)
                          (member term blocked :test #'equal))
                      term
                      (visit binding (cons term blocked)))))
               (effect-scheme
                (destructuring-bind (tag variables input output constraints) term
                  (let ((scope (append variables blocked)))
                    (list tag variables (visit input scope) (visit output scope)
                          (mapcar (lambda (constraint) (visit constraint scope))
                                  constraints)))))
               (cons
                (cons (first term)
                      (mapcar (lambda (part) (visit part blocked)) (rest term))))
               (t term))))
    (visit term nil)))

(fn print-body (body) (-> (body) null)
  "Print a `body' of code."
  (loop
    :with bodies := (list body)
    :with latest-body-id := 0
    :for body-id :from 0
    :for body := (pop bodies)
    :while body
    :do
    (destructuring-bind (locals slots entry) body
      (format t "  Body[~a]:~%" body-id)
      (format t "    #locals=~a~@[, slots=~A~]~%" locals slots)
      (loop
        :with blocks := (list entry)
        :with latest-block-id := 0
        :for block-id :from 0
        :for b := (pop blocks)
        :while b
        :do
        (destructuring-bind (insts terminator) b
          (format t "    Block[~a]:~%" block-id)
          (loop
            :for inst-id :from 0
            :for (opcode . args) :in insts
            :do (format t "      [~a]: " inst-id)
            :if (member opcode '(:make-closure :make-recursive-closure)) :do
              (setf bodies (append bodies (list (first args))))
              (format t "(~a Body[~a])" opcode (incf latest-body-id))
            :else :do
              (format t "~a" (cons opcode args))
            :do (fresh-line))
          (format t "      Terminator: ")
          (etypecase terminator
            ;; No new blocks to discover
            ((eql :end) (format t "END~%"))
            (terminator-jump
             (format t "JUMP(Block[~a])~%" (incf latest-block-id))
             (setf blocks (append blocks (list (second terminator)))))
            (terminator-branch
             (format t "Branch(Block[~a], Block[~a])~%"
                     (incf latest-block-id) (incf latest-block-id))
             (setf blocks (append blocks (cdr terminator))))))))))

(fn print-section (heading lines) (-> (string (list+ string)) null)
  "Print some section with a `heading' and a sequence of `lines'."
  (when lines
    (format t "  ~A:~%~{~A~%~}" heading
            (loop :for line :in lines :collect (indent-lines line 6)))))

(fn print-effect (input output pending) (-> (row row (list+ string)) null)
  "Print an effect with local aliases for closure types in its rows."
  (let ((aliases (make-hash-table :test #'equal))
        (definitions nil))
    (flet ((closure-alias (type)
             (or (gethash type aliases)
                 (let ((name (format nil "C~D" (hash-table-count aliases))))
                   (push (format nil "~A = ~A" name (term-text type)) definitions)
                   (setf (gethash type aliases) name)))))
      (format t "  ~A: ~A -- ~A~%"
              (if pending "Pending Effect" "Effect")
              (term-text input #'closure-alias)
              (term-text output #'closure-alias)))
    (print-section "Pending obligations" pending)
    (print-section "Closure types" (nreverse definitions))))

(fn print-analysis (name analysis &optional body)
    (-> (string analysis &optional body) null)
  "Print the complete `analysis' from analysing `body' with `name'."
  (format t "~A:~%" name)
  (when body
    (print-body body))
  (let ((old (analysis-constraints analysis)))
    (handler-case
        (multiple-value-bind (constraints rows types pending) (solve analysis)
          (flet ((show-term (term) (term-text (normalise-trace-term term rows types)))
                 (show-row (row) (term-text (normalise-row row rows types))))
            (flet ((effect-row (row)
                     (if pending
                         (normalise-trace-term row rows types)
                         (normalise-row row rows types))))
              (print-effect (effect-row (analysis-input analysis))
                            (effect-row (analysis-output analysis))
                            (mapcar #'show-term pending)))
            (print-section "Row substitutions"
                           (loop :for id :in (sorted-keys rows)
                                 :collect (format nil "R~D = ~A" id
                                                  (show-row (gethash id rows)))))
            (print-section "Type substitutions"
                           (loop :for id :in (sorted-keys types)
                                 :for type := (gethash id types)
                                 :unless (equal type (list :type id))
                                   :collect (format nil "T~D = ~A" id
                                                    (term-text type))))
            (print-section "Derived constraints"
                           (mapcar #'term-text (ldiff constraints old)))))
      (contradiction (failure)
        (format t "  Failure: ~A~%" (contradiction-description failure)))
      (solver-limit (limit)
        (format t "  Solver limit: ~A~%" limit)))
    (print-section "Raw constraints" (mapcar #'term-text old)))
  (terpri))
