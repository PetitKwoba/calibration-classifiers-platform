(in-package #:calibration-classifiers)

(defun alist-value (key alist)
  (let ((entry (assoc key alist :test #'equal)))
    (if entry (second entry) 0d0)))

(defun maximum-alist-key (alist)
  (first (reduce (lambda (left right)
                   (if (> (second right) (second left)) right left))
                 alist)))

(defun class-list (examples)
  (remove-duplicates
   (loop for example in examples
         append (cons (example-label example)
                      (when (listp (example-probability example))
                        (mapcar #'first (example-probability example)))))
   :test #'equal))

(defun compute-accuracy (items &key (threshold 0.5d0))
  "Compute binary threshold accuracy or multiclass argmax accuracy."
  (unless (and (listp items) items)
    (error "Accuracy requires a non-empty list."))
  (/ (count-if
      (lambda (item)
        (cond
          ((and (= (length item) 2) (realp (first item)))
           (ensure-binary-label (second item))
           (eql (if (>= (first item) threshold) 1 0) (second item)))
          ((= (length item) 4)
           (validate-example item)
           (let ((probability (example-probability item)))
             (equal (if (realp probability)
                        (if (>= probability threshold) 1 0)
                        (maximum-alist-key probability))
                    (example-label item))))
          (t (error "Invalid item for accuracy: ~S." item))))
      items)
     (coerce (length items) 'double-float)))

(defun binary-auc-from-pairs (pairs)
  (let ((positives (remove 1 pairs :key #'second :test-not #'eql))
        (negatives (remove 0 pairs :key #'second :test-not #'eql)))
    (unless (and positives negatives)
      (error "ROC AUC requires at least one positive and one negative."))
    (/ (loop for positive in positives
             sum (loop for negative in negatives
                       for p = (first positive)
                       for n = (first negative)
                       sum (cond ((> p n) 1d0)
                                 ((= p n) 0.5d0)
                                 (t 0d0))))
       (* (length positives) (length negatives) 1d0))))

(defun compute-roc-auc (items)
  "Compute binary ROC AUC, or one-vs-rest AUC values for multiclass examples."
  (unless (and (listp items) items)
    (error "ROC AUC requires a non-empty list."))
  (if (and (= (length (first items)) 4)
           (listp (example-probability (first items))))
      (loop for class in (class-list items)
            collect
            (list class
                  (binary-auc-from-pairs
                   (mapcar
                    (lambda (example)
                      (list (alist-value class (example-probability example))
                            (if (equal class (example-label example)) 1 0)))
                    items))))
      (binary-auc-from-pairs (normalized-probability-pairs items))))

(defun ensure-multiclass-examples (examples)
  (unless (and (listp examples) examples)
    (error "Multiclass metrics require non-empty examples."))
  (dolist (example examples)
    (validate-example example)
    (unless (probability-alist-p (example-probability example))
      (error "Multiclass metrics require probability alists.")))
  examples)

(defun compute-multiclass-brier (examples)
  "Compute the multiclass Brier score averaged by observation."
  (ensure-multiclass-examples examples)
  (let ((classes (class-list examples)))
    (/ (loop for example in examples
             sum (loop for class in classes
                       for target = (if (equal class (example-label example))
                                        1d0 0d0)
                       sum (expt (- (alist-value
                                    class (example-probability example))
                                   target)
                                2)))
       (coerce (length examples) 'double-float))))

(defun compute-multiclass-log-loss (examples)
  "Compute mean negative log probability assigned to the true class."
  (ensure-multiclass-examples examples)
  (/ (- (loop for example in examples
              sum (log (clip-probability
                        (alist-value (example-label example)
                                     (example-probability example))))))
     (coerce (length examples) 'double-float)))

(defun compute-classwise-ece (examples &key (bins 10))
  "Return (CLASS ECE) values using one-vs-rest labels."
  (ensure-multiclass-examples examples)
  (loop for class in (class-list examples)
        collect
        (list class
              (compute-ece
               (mapcar
                (lambda (example)
                  (list (alist-value class (example-probability example))
                        (if (equal class (example-label example)) 1 0)))
                examples)
               :bins bins))))

(defun softmax-alist (scores &optional (temperature 1d0))
  (unless (and (numeric-alist-p scores) (realp temperature) (> temperature 0))
    (error "Softmax requires class scores and a positive temperature."))
  (let* ((scaled (mapcar (lambda (entry)
                           (list (first entry) (/ (second entry) temperature)))
                         scores))
         (maximum (reduce #'max scaled :key #'second))
         (exponentials
           (mapcar (lambda (entry)
                     (list (first entry) (exp (- (second entry) maximum))))
                   scaled))
         (total (reduce #'+ exponentials :key #'second)))
    (mapcar (lambda (entry) (list (first entry) (/ (second entry) total)))
            exponentials)))

(defun temperature-training-pair (item)
  (cond
    ((and (listp item) (= 2 (length item))
          (numeric-alist-p (first item)))
     (ensure-label (second item))
     item)
    ((and (listp item) (= 4 (length item))
          (numeric-alist-p (example-score item)))
     (list (example-score item) (example-label item)))
    (t (error "Expected (SCORES LABEL) or a multiclass example."))))

(defun temperature-loss (pairs temperature)
  (/ (- (loop for (scores label) in pairs
              sum (log (clip-probability
                        (alist-value label (softmax-alist scores temperature))))))
     (coerce (length pairs) 'double-float)))

(defun fit-temperature-calibrator
    (items &key (iterations 500) (learning-rate 0.05d0))
  "Fit a positive temperature by optimizing log-temperature."
  (let ((pairs (mapcar #'temperature-training-pair items))
        (log-temperature 0d0)
        (step 1d-4))
    (loop repeat iterations
          for temperature = (exp log-temperature)
          for upper = (temperature-loss pairs (* temperature (exp step)))
          for lower = (temperature-loss pairs (* temperature (exp (- step))))
          for gradient = (/ (- upper lower) (* 2d0 step))
          do (decf log-temperature (* learning-rate gradient))
             (setf log-temperature (min 5d0 (max -5d0 log-temperature))))
    (exp log-temperature)))

(defun temperature-calibrate (temperature score-rows)
  "Apply TEMPERATURE to each multiclass score association list."
  (unless (and (realp temperature) (> temperature 0) (listp score-rows))
    (error "Invalid temperature or score rows."))
  (mapcar (lambda (scores) (softmax-alist scores temperature)) score-rows))

(defun equal-frequency-bins (pairs bin-count)
  (let* ((sorted (sort (copy-list pairs) #'< :key #'first))
         (size (ceiling (length sorted) bin-count)))
    (loop for start from 0 below (length sorted) by size
          for chunk = (subseq sorted start (min (length sorted) (+ start size)))
          collect
          (list (first (first chunk))
                (first (car (last chunk)))
                (/ (reduce #'+ chunk :key #'second)
                   (coerce (length chunk) 'double-float))))))

(defun fit-histogram-calibrator
    (items &key (bins 10) (strategy :equal-width))
  "Fit equal-width or equal-frequency binary histogram calibration."
  (unless (and (integerp bins) (> bins 0))
    (error "Histogram bins must be positive."))
  (let ((pairs (normalized-probability-pairs items)))
    (list :strategy strategy
          :bins
          (case strategy
            (:equal-width
             (loop for bin in (bin-probabilities pairs :bins bins)
                   when (plusp (third bin))
                     collect (list (first bin) (second bin) (fifth bin))))
            (:equal-frequency (equal-frequency-bins pairs bins))
            (otherwise
             (error "Histogram strategy must be :EQUAL-WIDTH or :EQUAL-FREQUENCY."))))))

(defun histogram-calibrate (model probabilities)
  "Apply a fitted histogram step mapping to PROBABILITIES."
  (let ((bins (getf model :bins)))
    (unless (and bins (listp probabilities))
      (error "Invalid histogram model or probabilities."))
    (mapcar
     (lambda (probability)
       (ensure-probability probability)
       (third
        (or (find-if (lambda (bin)
                       (<= (first bin) probability (second bin)))
                     bins)
            (if (< probability (first (first bins)))
                (first bins)
                (car (last bins))))))
     probabilities)))

