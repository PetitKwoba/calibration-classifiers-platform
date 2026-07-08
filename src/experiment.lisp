(in-package #:calibration-classifiers)

(defun classifier-prediction-examples (model dataset)
  (mapcar
   (lambda (example)
     (let* ((features (example-features example))
            (scores (predict-scores model features))
            (probabilities (predict-probabilities model features)))
       (make-example features (example-label example) scores probabilities)))
   dataset))

(defun compute-confusion-matrix (examples)
  "Return rows shaped as (ACTUAL ((PREDICTED COUNT) ...))."
  (ensure-multiclass-examples examples)
  (let ((classes (class-list examples)))
    (mapcar
     (lambda (actual)
       (list actual
             (mapcar
              (lambda (predicted)
                (list predicted
                      (count-if
                       (lambda (example)
                         (and (equal actual (example-label example))
                              (equal predicted
                                     (maximum-alist-key
                                      (example-probability example)))))
                       examples)))
              classes)))
     classes)))

(defun experiment-metrics (examples bins)
  (list :accuracy (compute-accuracy examples)
        :auc (compute-roc-auc examples)
        :brier (compute-multiclass-brier examples)
        :log-loss (compute-multiclass-log-loss examples)
        :classwise-ece (compute-classwise-ece examples :bins bins)))

(defun multiclass-reliability (examples bins)
  (loop for class in (class-list examples)
        collect
        (list class
              (compute-reliability-points
               (mapcar
                (lambda (example)
                  (list (alist-value class (example-probability example))
                        (if (equal class (example-label example)) 1 0)))
                examples)
               :bins bins))))

(defun confidence-histogram (examples bins)
  (let ((counts (make-array bins :initial-element 0)))
    (dolist (example examples)
      (let* ((confidence
               (reduce #'max (example-probability example) :key #'second))
             (index (min (1- bins) (floor (* confidence bins)))))
        (incf (aref counts index))))
    (loop for index below bins
          collect
          (list (/ index (coerce bins 'double-float))
                (/ (1+ index) (coerce bins 'double-float))
                (aref counts index)))))

(defun binary-score-pairs (examples positive-class)
  (mapcar
   (lambda (example)
     (let* ((scores (example-score example))
            (positive-score (alist-value positive-class scores))
            (negative-score
              (reduce #'max
                      (remove positive-class scores :key #'first
                                                    :test #'equal)
                      :key #'second)))
       (list (- positive-score negative-score)
             (if (equal positive-class (example-label example)) 1 0))))
   examples))

(defun binary-probability-pairs (examples positive-class)
  (mapcar
   (lambda (example)
     (list (alist-value positive-class (example-probability example))
           (if (equal positive-class (example-label example)) 1 0)))
   examples))

(defun probabilities-to-binary-examples
    (examples calibrated-probabilities negative-class positive-class)
  (mapcar
   (lambda (example probability)
     (make-example
      (example-features example)
      (example-label example)
      (example-score example)
      (list (list negative-class (- 1d0 probability))
            (list positive-class probability))))
   examples calibrated-probabilities))

(defun apply-experiment-calibrator
    (calibrator calibration-examples evaluation-examples classes)
  (case calibrator
    (:none (values evaluation-examples nil))
    (:temperature
     (let ((temperature (fit-temperature-calibrator calibration-examples)))
       (values
        (mapcar
         (lambda (example probability)
           (make-example (example-features example)
                         (example-label example)
                         (example-score example)
                         probability))
         evaluation-examples
         (temperature-calibrate
          temperature (mapcar #'example-score evaluation-examples)))
        (list :type :temperature :value temperature))))
    ((:platt :isotonic :histogram-equal-width :histogram-equal-frequency)
     (unless (= 2 (length classes))
       (error "~A calibration currently requires exactly two classes."
              calibrator))
     (let ((negative-class (first classes))
           (positive-class (second classes)))
       (case calibrator
         (:platt
          (let* ((model
                   (fit-logistic-calibrator
                    (binary-score-pairs calibration-examples positive-class)))
                 (scores
                   (mapcar #'first
                           (binary-score-pairs evaluation-examples
                                               positive-class)))
                 (probabilities (calibrate-probabilities model scores)))
            (values
             (probabilities-to-binary-examples
              evaluation-examples probabilities
              negative-class positive-class)
             (list :type :platt :parameters model))))
         (:isotonic
          (let* ((model
                   (isotonic-fit
                    (binary-score-pairs calibration-examples positive-class)))
                 (scores
                   (mapcar #'first
                           (binary-score-pairs evaluation-examples
                                               positive-class)))
                 (probabilities (isotonic-calibrate model scores)))
            (values
             (probabilities-to-binary-examples
              evaluation-examples probabilities
              negative-class positive-class)
             (list :type :isotonic :breakpoints model))))
         ((:histogram-equal-width :histogram-equal-frequency)
          (let* ((strategy
                   (if (eq calibrator :histogram-equal-width)
                       :equal-width :equal-frequency))
                 (model
                   (fit-histogram-calibrator
                    (binary-probability-pairs
                     calibration-examples positive-class)
                    :strategy strategy))
                 (probabilities
                   (histogram-calibrate
                    model
                    (mapcar #'first
                            (binary-probability-pairs
                             evaluation-examples positive-class)))))
            (values
             (probabilities-to-binary-examples
              evaluation-examples probabilities
              negative-class positive-class)
             (list :type :histogram :parameters model)))))))
    (otherwise (error "Unsupported calibrator ~S." calibrator))))

(defun run-classifier-experiment
    (scenario &key (classifier :logistic-regression) (calibrator :platt)
                   (count 240) (bins 10) (seed 2402313)
                   (ratios '(0.6d0 0.2d0 0.2d0)) (iterations 200)
                   dataset)
  "Train, calibrate, and evaluate a classifier without split leakage."
  (let ((dataset (or dataset
                     (make-scenario-dataset scenario :count count :seed seed))))
    (multiple-value-bind (training calibration evaluation split-indices)
        (stratified-split-dataset dataset :ratios ratios :seed seed)
      (let* ((model
               (fit-classifier classifier training :seed seed
                                                   :iterations iterations))
             (classes (getf model :classes))
             (calibration-predictions
               (classifier-prediction-examples model calibration))
             (baseline (classifier-prediction-examples model evaluation)))
        (multiple-value-bind (calibrated calibration-model)
            (apply-experiment-calibrator
             calibrator calibration-predictions baseline classes)
          (list
           :status :completed
           :configuration
           (list :scenario scenario :classifier classifier
                 :calibrator calibrator :count count :bins bins
                 :seed seed :ratios ratios :iterations iterations)
           :split-counts
           (list (length training) (length calibration) (length evaluation))
           :split-indices split-indices
           :classes classes
           :baseline-metrics (experiment-metrics baseline bins)
           :calibrated-metrics (experiment-metrics calibrated bins)
           :reliability (multiclass-reliability calibrated bins)
           :confidence-histogram (confidence-histogram calibrated bins)
           :confusion-matrix (compute-confusion-matrix calibrated)
           :calibration-model calibration-model
           :model model))))))
