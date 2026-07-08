(defpackage #:calibration-classifiers
  (:use #:cl)
  (:export
   #:make-example
   #:validate-example
   #:example-features
   #:example-label
   #:example-score
   #:example-probability
   #:probability-label-pairs
   #:split-dataset
   #:stratified-split-dataset
   #:clip-probability
   #:sigmoid
   #:logistic-score
   #:rule-based-score
   #:generate-loan-dataset
   #:generate-triage-dataset
   #:generate-fraud-dataset
   #:make-scenario-dataset
   #:bin-probabilities
   #:compute-reliability-points
   #:compute-ece
   #:compute-mce
   #:compute-brier
   #:compute-log-loss
   #:compute-accuracy
   #:compute-roc-auc
   #:compute-multiclass-brier
   #:compute-multiclass-log-loss
   #:compute-classwise-ece
   #:fit-logistic-calibrator
   #:calibrate-probabilities
   #:isotonic-fit
   #:isotonic-calibrate
   #:fit-temperature-calibrator
   #:temperature-calibrate
   #:fit-histogram-calibrator
   #:histogram-calibrate
   #:fit-classifier
   #:predict-scores
   #:predict-probabilities
   #:predict-class
   #:compute-confusion-matrix
   #:run-classifier-experiment
   #:parse-cli-arguments
   #:run-cli
   #:save-model
   #:load-model
   #:run-experiment
   #:run-all-experiments
   #:write-experiment-reports
   #:main))

(defpackage #:calibration-classifiers/tests
  (:use #:cl #:calibration-classifiers))
