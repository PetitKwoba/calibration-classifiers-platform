(in-package #:calibration-classifiers)

(defun probability-label-pair (item)
  (cond
    ((and (listp item) (= 2 (length item)))
     (ensure-probability (first item))
     (unless (realp (first item))
       (error "Binary metrics require numeric probabilities."))
     (ensure-binary-label (second item))
     (list (coerce (first item) 'double-float) (second item)))
    ((and (listp item) (= 4 (length item)))
     (validate-example item)
     (unless (realp (example-probability item))
       (error "Binary metrics require numeric probabilities."))
     (ensure-binary-label (example-label item))
     (list (coerce (example-probability item) 'double-float)
           (example-label item)))
    (t (error "Expected a (PROBABILITY LABEL) pair or example, received ~S."
              item))))

(defun normalized-probability-pairs (items)
  (unless (and (listp items) items)
    (error "Calibration metrics require a non-empty list."))
  (mapcar #'probability-label-pair items))

(defun bin-probabilities (items &key (bins 10))
  "Return equal-width bins as (LOWER UPPER COUNT CONFIDENCE ACCURACY).

Bins use [LOWER,UPPER), except that the final bin includes probability 1."
  (unless (and (integerp bins) (> bins 0))
    (error "BINS must be a positive integer, received ~S." bins))
  (let ((pairs (normalized-probability-pairs items))
        (counts (make-array bins :initial-element 0))
        (probability-sums (make-array bins :initial-element 0d0))
        (label-sums (make-array bins :initial-element 0d0)))
    (dolist (pair pairs)
      ;; MIN places the otherwise out-of-range endpoint 1.0 in the final bin.
      (let* ((probability (first pair))
             (index (min (1- bins) (floor (* probability bins)))))
        (incf (aref counts index))
        (incf (aref probability-sums index) probability)
        (incf (aref label-sums index) (second pair))))
    (loop for index below bins
          for count = (aref counts index)
          for lower = (/ index (coerce bins 'double-float))
          for upper = (/ (1+ index) (coerce bins 'double-float))
          collect
          (if (zerop count)
              (list lower upper 0 nil nil)
              (list lower upper count
                    (/ (aref probability-sums index) count)
                    (/ (aref label-sums index) count))))))

(defun compute-reliability-points (items &key (bins 10))
  "Return non-empty reliability points as (CONFIDENCE ACCURACY) lists."
  (loop for bin in (bin-probabilities items :bins bins)
        when (plusp (third bin))
          collect (list (fourth bin) (fifth bin))))

(defun compute-ece (items &key (bins 10))
  "Compute Expected Calibration Error using equal-width bins."
  (let* ((statistics (bin-probabilities items :bins bins))
         (total (reduce #'+ statistics :key #'third)))
    (/ (loop for bin in statistics
             when (plusp (third bin))
               sum (* (third bin) (abs (- (fifth bin) (fourth bin)))))
       (coerce total 'double-float))))

(defun compute-mce (items &key (bins 10))
  "Compute Maximum Calibration Error over non-empty bins."
  (reduce #'max (bin-probabilities items :bins bins)
          :key (lambda (bin)
                 (if (plusp (third bin))
                     (abs (- (fifth bin) (fourth bin)))
                     0d0))
          :initial-value 0d0))

(defun compute-brier (items)
  "Compute the mean squared error of predicted probabilities."
  (let ((pairs (normalized-probability-pairs items)))
    (/ (reduce #'+ pairs
               :key (lambda (pair)
                      (expt (- (first pair) (second pair)) 2))
               :initial-value 0d0)
       (coerce (length pairs) 'double-float))))

(defun compute-log-loss (items)
  "Compute binary cross-entropy, clipping only for numerical safety."
  (let ((pairs (normalized-probability-pairs items)))
    (/ (- (reduce
           #'+ pairs
           :key (lambda (pair)
                  (let ((probability (clip-probability (first pair)))
                        (label (second pair)))
                    (+ (* label (log probability))
                       (* (- 1 label) (log (- 1d0 probability))))))
           :initial-value 0d0))
       (coerce (length pairs) 'double-float))))

(defun score-label-pair (item)
  (cond
    ((and (listp item) (= 2 (length item))
          (realp (first item)))
     (ensure-binary-label (second item))
     (list (coerce (first item) 'double-float) (second item)))
    ((and (listp item) (= 4 (length item)))
     (validate-example item)
     (unless (realp (example-score item))
       (error "Binary calibrators require numeric scores."))
     (ensure-binary-label (example-label item))
     (list (coerce (example-score item) 'double-float)
           (example-label item)))
    (t (error "Expected a (SCORE LABEL) pair or example, received ~S." item))))

(defun normalized-score-pairs (items)
  (unless (and (listp items) items)
    (error "Calibrator fitting requires a non-empty list."))
  (mapcar #'score-label-pair items))

(defun fit-logistic-calibrator
    (items &key (iterations 3000) (learning-rate 0.05d0)
                (tolerance 1d-8) (regularization 1d-6))
  "Fit and return Platt-style (A B) parameters using batch gradient descent."
  (unless (and (integerp iterations) (> iterations 0)
               (realp learning-rate) (> learning-rate 0)
               (realp tolerance) (>= tolerance 0)
               (realp regularization) (>= regularization 0))
    (error "Invalid logistic calibrator optimization settings."))
  (let* ((pairs (normalized-score-pairs items))
         (count (coerce (length pairs) 'double-float))
         (a 1d0)
         (b 0d0))
    (loop repeat iterations
          for gradient-a =
            (+ (/ (loop for (score label) in pairs
                        sum (* (- (sigmoid (+ (* a score) b)) label) score))
                  count)
               (* regularization a))
          for gradient-b =
            (/ (loop for (score label) in pairs
                     sum (- (sigmoid (+ (* a score) b)) label))
               count)
          do (decf a (* learning-rate gradient-a))
             (decf b (* learning-rate gradient-b))
          when (< (max (abs gradient-a) (abs gradient-b)) tolerance)
            do (loop-finish))
    (list a b)))

(defun calibrate-probabilities (model scores)
  "Apply Platt MODEL (A B) to a list of raw SCORES."
  (unless (and (listp model) (= 2 (length model))
               (every #'realp model) (listp scores) (every #'realp scores))
    (error "Expected a numeric (A B) model and a list of real scores."))
  (destructuring-bind (a b) model
    (mapcar (lambda (score) (sigmoid (+ (* a score) b))) scores)))

(defun make-isotonic-block (score label)
  (list score score 1 (coerce label 'double-float) (coerce label 'double-float)))

(defun merge-isotonic-blocks (older newer)
  (let* ((weight (+ (third older) (third newer)))
         (sum (+ (fourth older) (fourth newer))))
    (list (first older) (second newer) weight sum (/ sum weight))))

(defun group-tied-scores (pairs)
  (let ((groups nil))
    (dolist (pair pairs (nreverse groups))
      (destructuring-bind (score label) pair
        (if (and groups (= score (first (first groups))))
            (let ((block (first groups)))
              (incf (third block))
              (incf (fourth block) label)
              (setf (fifth block) (/ (fourth block) (third block))))
            (push (make-isotonic-block score label) groups))))))

(defun isotonic-fit (items)
  "Fit Pool Adjacent Violators and return (MAX-SCORE PROBABILITY) breakpoints."
  (let* ((pairs (sort (copy-list (normalized-score-pairs items))
                      #'< :key #'first))
         (blocks (group-tied-scores pairs))
         (stack nil))
    (dolist (block blocks)
      (push block stack)
      ;; STACK is newest-first. Merge while the older mean exceeds the newer
      ;; mean, which is exactly the monotonicity violation handled by PAV.
      (loop while (and (second stack)
                       (> (fifth (second stack)) (fifth (first stack))))
            for newer = (first stack)
            for older = (second stack)
            do (setf stack
                     (cons (merge-isotonic-blocks older newer) (cddr stack)))))
    (mapcar (lambda (block) (list (second block) (fifth block)))
            (nreverse stack))))

(defun isotonic-calibrate (model scores)
  "Apply isotonic breakpoints to SCORES using a bounded step function."
  (unless (and (listp model) model (listp scores)
               (every (lambda (point)
                        (and (listp point) (= 2 (length point))
                             (realp (first point))
                             (realp (second point))
                             (<= 0 (second point) 1)))
                      model)
               (every #'realp scores))
    (error "Invalid isotonic model or score list."))
  (mapcar
   (lambda (score)
     (second (or (find-if (lambda (point) (<= score (first point))) model)
                 (car (last model)))))
   scores))
