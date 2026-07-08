(in-package #:calibration-classifiers)

(defconstant +probability-epsilon+ 1d-15)

(defun ensure-label (label)
  (unless (or (numberp label) (stringp label) (symbolp label))
    (error "Label must be a number, string, or symbol, received ~S." label))
  (when (null label)
    (error "NIL is reserved for a missing label."))
  label)

(defun ensure-binary-label (label)
  (unless (or (eql label 0) (eql label 1))
    (error "Binary label must be 0 or 1, received ~S." label))
  label)

(defun numeric-alist-p (value)
  (and (listp value) value
       (every (lambda (entry)
                (and (listp entry) (= 2 (length entry))
                     (realp (second entry))))
              value)))

(defun probability-alist-p (value)
  (and (numeric-alist-p value)
       (every (lambda (entry) (<= 0 (second entry) 1)) value)
       (<= (abs (- 1d0 (reduce #'+ value :key #'second))) 1d-6)))

(defun ensure-probability (probability)
  (unless (or (and (realp probability) (<= 0 probability 1))
              (probability-alist-p probability))
    (error "Probability must be in [0,1] or a normalized class alist, received ~S."
           probability))
  probability)

(defun make-example (features label score probability)
  "Create a validated (FEATURES LABEL SCORE PROBABILITY) example list."
  (unless (listp features)
    (error "Features must be represented as a list, received ~S." features))
  (ensure-label label)
  (unless (or (realp score) (numeric-alist-p score))
    (error "Score must be real or a class-score alist, received ~S." score))
  (ensure-probability probability)
  (list features label score probability))

(defun validate-example (example)
  "Signal an error for an invalid example; otherwise return true."
  (unless (and (listp example) (= 4 (length example)))
    (error "An example must be a four-element list, received ~S." example))
  (apply #'make-example example)
  t)

(defun example-features (example)
  "Return the feature list stored in EXAMPLE."
  (validate-example example)
  (first example))

(defun example-label (example)
  "Return the binary label stored in EXAMPLE."
  (validate-example example)
  (second example))

(defun example-score (example)
  "Return the raw classifier score stored in EXAMPLE."
  (validate-example example)
  (third example))

(defun example-probability (example)
  "Return the predicted probability stored in EXAMPLE."
  (validate-example example)
  (fourth example))

(defun probability-label-pairs (dataset)
  "Convert examples into (PROBABILITY LABEL) pairs."
  (mapcar (lambda (example)
            (list (example-probability example) (example-label example)))
          dataset))

(defun clip-probability (probability &optional (epsilon +probability-epsilon+))
  "Clip PROBABILITY away from zero and one for safe logarithms."
  (unless (and (realp probability) (realp epsilon)
               (< 0 epsilon 0.5d0))
    (error "Probability and epsilon must be real; epsilon must be in (0,0.5)."))
  (min (- 1d0 epsilon) (max epsilon (coerce probability 'double-float))))

(defun sigmoid (value)
  "Compute a numerically stable logistic sigmoid."
  (unless (realp value)
    (error "Sigmoid input must be real, received ~S." value))
  (let ((x (coerce value 'double-float)))
    ;; Using two algebraic forms avoids overflow in EXP for large magnitudes.
    (if (>= x 0d0)
        (/ 1d0 (+ 1d0 (exp (- x))))
        (let ((ex (exp x)))
          (/ ex (+ 1d0 ex))))))

(defun logistic-score (features weights &key (bias 0d0))
  "Return sigmoid(BIAS + dot(FEATURES, WEIGHTS))."
  (unless (and (listp features) (listp weights)
               (= (length features) (length weights))
               (every #'realp features) (every #'realp weights)
               (realp bias))
    (error "Features and weights must be equal-length real-number lists."))
  (sigmoid (+ (coerce bias 'double-float)
              (reduce #'+ (mapcar #'* features weights)
                      :initial-value 0d0))))

(defun rule-based-score (features &key (risk-value t))
  "Map the fraction of FEATURES equal to RISK-VALUE to a probability."
  (unless (and (listp features) features)
    (error "Rule-based scoring requires a non-empty feature list."))
  (/ (count risk-value features :test #'equal)
     (coerce (length features) 'double-float)))

(defun split-dataset (dataset &key (calibration-ratio 0.6d0))
  "Deterministically split DATASET and return calibration and evaluation values."
  (unless (and (listp dataset) (> (length dataset) 1)
               (realp calibration-ratio)
               (< 0 calibration-ratio 1))
    (error "A split needs at least two examples and a ratio in (0,1)."))
  (mapc #'validate-example dataset)
  (let ((split-point
          (max 1 (min (1- (length dataset))
                      (floor (* (length dataset) calibration-ratio))))))
    (values (subseq dataset 0 split-point)
            (subseq dataset split-point))))
