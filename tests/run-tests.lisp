(require :asdf)

(let* ((script-directory (uiop:pathname-directory-pathname *load-truename*))
       (project-directory (uiop:pathname-parent-directory-pathname script-directory)))
  (asdf:load-asd (merge-pathnames "calibration-classifiers.asd" project-directory))
  ;; Force recompilation when SB-COVER was enabled by the invoking command.
  (asdf:load-system "calibration-classifiers"
                    :force (not (null (find-package "SB-COVER")))))

(in-package #:calibration-classifiers/tests)

(defvar *tests* nil)
(defvar *failures* 0)

(defmacro deftest (name &body body)
  `(push (cons ',name (lambda () ,@body)) *tests*))

(defun check (condition format-control &rest arguments)
  (unless condition
    (error (apply #'format nil format-control arguments))))

(defun approximately= (left right &optional (epsilon 1d-6))
  (<= (abs (- left right)) epsilon))

(defmacro signals-error (&body body)
  `(handler-case (progn ,@body nil)
     (error () t)))

(deftest example-shape-and-validation
  (let ((example (make-example '(0.2d0 0.8d0) 1 0.7d0 0.65d0)))
    (check (= 4 (length example)) "Example must contain four fields.")
    (check (equal '(0.2d0 0.8d0) (example-features example)) "Features changed.")
    (check (= 1 (example-label example)) "Incorrect label.")
    (check (approximately= 0.7d0 (example-score example)) "Incorrect score.")
    (check (approximately= 0.65d0 (example-probability example)) "Incorrect probability.")
    (check (validate-example example) "Valid example was rejected."))
  (check (signals-error (make-example '(1d0) nil 0d0 0.5d0))
         "Invalid labels must be rejected.")
  (check (signals-error (make-example '(1d0) 1 0d0 1.1d0))
         "Out-of-range probabilities must be rejected."))

(deftest numerical-helpers
  (check (approximately= 0.5d0 (sigmoid 0d0)) "sigmoid(0) must be 0.5.")
  (check (> (sigmoid 1000d0) 0.999d0) "Positive sigmoid is unstable.")
  (check (< (sigmoid -1000d0) 0.001d0) "Negative sigmoid is unstable.")
  (check (approximately= 0.2d0 (clip-probability 0.2d0)) "Unexpected clipping.")
  (check (> (clip-probability 0d0) 0d0) "Zero must be clipped for log-loss.")
  (check (< (clip-probability 1d0) 1d0) "One must be clipped for log-loss.")
  (check (approximately= 0.5d0 (logistic-score '(1d0 2d0) '(0.5d0 -0.25d0)))
         "Linear score is incorrect.")
  (check (approximately= 0.5d0 (rule-based-score '(t nil t nil) :risk-value t))
         "Rule-based probability is incorrect."))

(deftest bin-boundaries-and-reliability
  (let* ((pairs '((0d0 0) (0.2d0 0) (0.5d0 1) (0.8d0 1) (1d0 1)))
         (bins (bin-probabilities pairs :bins 5))
         (points (compute-reliability-points pairs :bins 5)))
    (check (= 5 (length bins)) "Expected five bins.")
    (check (= 1 (third (first bins))) "Probability 0 must be in the first bin.")
    (check (= 2 (third (fifth bins))) "Probability 1 must be in the final bin.")
    (check (= 4 (length points)) "Empty reliability bins must be omitted."))
  (check (signals-error (bin-probabilities '((0.5d0 1)) :bins 0))
         "Zero bins must be rejected.")
  (check (signals-error (bin-probabilities '((1.2d0 1)) :bins 5))
         "Invalid probabilities must be rejected."))

(deftest known-calibration-metrics
  (let ((pairs '((0.1d0 0) (0.4d0 0) (0.6d0 1) (0.9d0 1))))
    (check (approximately= 0.25d0 (compute-ece pairs :bins 2))
           "Known ECE differs.")
    (check (approximately= 0.25d0 (compute-mce pairs :bins 2))
           "Known MCE differs.")
    (check (approximately= 0.085d0 (compute-brier pairs))
           "Known Brier score differs.")
    (check (approximately= 0.3080930697d0 (compute-log-loss pairs) 1d-8)
           "Known log-loss differs."))
  (check (signals-error (compute-brier nil)) "Empty datasets must be rejected.")
  (check (signals-error (compute-log-loss '((0.5d0 3))))
         "Invalid labels must be rejected."))

(deftest scoring-and-dataset-generation
  (dolist (scenario '(:loan :triage :fraud))
    (let ((first (make-scenario-dataset scenario :count 60 :seed 12345))
          (second (make-scenario-dataset scenario :count 60 :seed 12345)))
      (check (equal first second) "~A dataset is not deterministic." scenario)
      (check (= 60 (length first)) "~A dataset has the wrong size." scenario)
      (check (every #'validate-example first) "~A produced invalid examples." scenario)
      (multiple-value-bind (calibration evaluation)
          (split-dataset first :calibration-ratio 0.6d0)
        (check (= 36 (length calibration)) "Calibration split has wrong size.")
        (check (= 24 (length evaluation)) "Evaluation split has wrong size."))))
  (check (signals-error (make-scenario-dataset :unknown))
         "Unknown scenarios must be rejected."))

(deftest platt-scaling
  (let* ((calibration
           (loop for index from -20 to 20
                 for score = (/ index 5d0)
                 for true-probability = (sigmoid (* 0.45d0 score))
                 for label = (if (> true-probability
                                    (/ (mod (+ (* index index) 17) 41) 41d0))
                                 1 0)
                 collect (list score label)))
         (before (compute-log-loss
                  (mapcar (lambda (pair)
                            (list (sigmoid (first pair)) (second pair)))
                          calibration)))
         (model (fit-logistic-calibrator calibration
                                         :iterations 5000
                                         :learning-rate 0.05d0))
         (after-probabilities
           (calibrate-probabilities model (mapcar #'first calibration)))
         (after (compute-log-loss
                 (mapcar #'list after-probabilities
                         (mapcar #'second calibration)))))
    (check (= 2 (length model)) "Platt model must be (A B).")
    (check (every #'numberp model) "Platt parameters must be finite numbers.")
    (check (< after before) "Platt scaling did not reduce log-loss.")))

(deftest isotonic-regression
  (let* ((training '((0d0 0) (0d0 1) (1d0 0) (2d0 1) (3d0 1)))
         (model (isotonic-fit training))
         (probabilities (mapcar #'second model))
         (calibrated (isotonic-calibrate model '(-1d0 0d0 1.5d0 4d0))))
    (check (loop for left in probabilities
                 for right in (rest probabilities)
                 always (<= left right))
           "Isotonic probabilities are not monotonic.")
    (check (= 4 (length calibrated)) "Isotonic calibration changed score count.")
    (check (every (lambda (value) (<= 0d0 value 1d0)) calibrated)
           "Isotonic probabilities are outside [0,1]."))
  (check (signals-error (isotonic-fit nil)) "Empty isotonic input must fail."))

(deftest end-to-end-reports
  (let* ((output (merge-pathnames
                  (format nil "calibration-tests-~D/" (get-universal-time))
                  (uiop:temporary-directory)))
         (results (run-all-experiments :count 90 :bins 6 :output-directory output)))
    (check (= 9 (length results)) "Expected three methods for three scenarios.")
    (dolist (scenario '("loan" "triage" "fraud"))
      (let ((summary (merge-pathnames (format nil "~A-summary.csv" scenario) output))
            (reliability
              (merge-pathnames (format nil "~A-reliability.csv" scenario) output)))
        (check (probe-file summary) "Missing summary report for ~A." scenario)
        (check (probe-file reliability) "Missing reliability report for ~A." scenario)
        (with-open-file (stream summary)
          (check (string= "scenario,method,ece,mce,brier,log_loss"
                          (read-line stream))
                 "Incorrect summary CSV header."))
        (with-open-file (stream reliability)
          (check (string= "scenario,method,bin,confidence,accuracy"
                          (read-line stream))
                 "Incorrect reliability CSV header."))))))

(deftest stratified-three-way-split
  (let ((dataset
          (loop for index below 100
                collect (make-example (list (coerce index 'double-float))
                                      (if (< index 70) 0 1) 0d0 0.5d0))))
    (multiple-value-bind (training calibration evaluation)
        (stratified-split-dataset dataset :ratios '(0.6d0 0.2d0 0.2d0)
                                         :seed 42)
      (check (= 60 (length training)) "Training split has the wrong size.")
      (check (= 20 (length calibration)) "Calibration split has the wrong size.")
      (check (= 20 (length evaluation)) "Evaluation split has the wrong size.")
      (check (and (null (intersection training calibration :test #'equal))
                  (null (intersection training evaluation :test #'equal))
                  (null (intersection calibration evaluation :test #'equal)))
             "Split partitions overlap.")
      (check (= 100 (length (remove-duplicates
                             (append training calibration evaluation)
                             :test #'equal)))
             "Split leaked or discarded examples."))))

(deftest accuracy-and-auc
  (let ((pairs '((0.1d0 0) (0.2d0 0) (0.8d0 1) (0.9d0 1))))
    (check (approximately= 1d0 (compute-accuracy pairs))
           "Binary accuracy is incorrect.")
    (check (approximately= 1d0 (compute-roc-auc pairs))
           "ROC AUC is incorrect."))
  (check (signals-error (compute-roc-auc '((0.1d0 0) (0.2d0 0))))
         "AUC must reject data without both classes."))

(deftest multiclass-metrics
  (let ((examples
          (list
           (make-example '(1d0 0d0) :a
                         '((:a 2d0) (:b 0d0) (:c -1d0))
                         '((:a 0.8d0) (:b 0.1d0) (:c 0.1d0)))
           (make-example '(0d0 1d0) :b
                         '((:a 0d0) (:b 2d0) (:c -1d0))
                         '((:a 0.1d0) (:b 0.8d0) (:c 0.1d0)))
           (make-example '(0d0 0d0) :c
                         '((:a -1d0) (:b 0d0) (:c 2d0))
                         '((:a 0.1d0) (:b 0.1d0) (:c 0.8d0))))))
    (check (approximately= 1d0 (compute-accuracy examples))
           "Multiclass accuracy is incorrect.")
    (check (approximately= 0.06d0 (compute-multiclass-brier examples))
           "Multiclass Brier score is incorrect.")
    (check (approximately= (- (log 0.8d0))
                           (compute-multiclass-log-loss examples))
           "Multiclass log-loss is incorrect.")
    (check (= 3 (length (compute-classwise-ece examples :bins 3)))
           "Expected one ECE value per class.")))

(deftest temperature-and-histogram-calibration
  (let* ((training
           (list
            (list '((:a 4d0) (:b 0d0)) :a)
            (list '((:a 3d0) (:b 0d0)) :a)
            (list '((:a 0d0) (:b 4d0)) :b)
            (list '((:a 0d0) (:b 3d0)) :b)))
         (temperature (fit-temperature-calibrator training))
         (probabilities
           (temperature-calibrate temperature
                                  (mapcar #'first training))))
    (check (> temperature 0d0) "Temperature must remain positive.")
    (check (every (lambda (row)
                    (approximately= 1d0
                                    (reduce #'+ row :key #'second)
                                    1d-8))
                  probabilities)
           "Temperature probabilities are not normalized."))
  (let* ((pairs '((0.05d0 0) (0.15d0 0) (0.75d0 1) (0.95d0 1)))
         (width (fit-histogram-calibrator pairs :bins 2
                                                :strategy :equal-width))
         (frequency (fit-histogram-calibrator pairs :bins 2
                                                    :strategy :equal-frequency)))
    (check (equal '(0d0 1d0)
                  (histogram-calibrate width '(0.1d0 0.9d0)))
           "Equal-width histogram calibration is incorrect.")
    (check (equal '(0d0 1d0)
                  (histogram-calibrate frequency '(0.1d0 0.9d0)))
           "Equal-frequency histogram calibration is incorrect.")))

(defun separable-dataset ()
  (loop for index from -20 to 20
        for x = (/ index 5d0)
        for y = (if (minusp x) 0 1)
        collect (make-example (list x (* 0.5d0 x)) y 0d0 0.5d0)))

(deftest educational-classifiers
  (dolist (algorithm '(:logistic-regression :naive-bayes :decision-tree
                       :random-forest :linear-svm :gradient-boosting
                       :neural-network))
    (let* ((dataset (separable-dataset))
           (model (fit-classifier algorithm dataset :seed 17
                                                    :iterations 300))
           (predictions
             (mapcar (lambda (example)
                       (predict-class model (example-features example)))
                     dataset))
           (accuracy
             (/ (count t (mapcar #'eql predictions
                                 (mapcar #'example-label dataset)))
                (coerce (length dataset) 'double-float))))
      (check (>= accuracy 0.75d0)
             "~A failed to learn separable data: ~,3F." algorithm accuracy)
      (dolist (example dataset)
        (let ((probabilities
                (predict-probabilities model (example-features example))))
          (check (approximately= 1d0
                                 (reduce #'+ probabilities :key #'second)
                                 1d-6)
                 "~A returned unnormalized probabilities." algorithm))))))

(defun multiclass-clusters ()
  (loop for class in '(:a :b :c)
        for center in '((-2d0 -2d0) (2d0 -2d0) (0d0 2d0))
        append
        (loop for offset from -6 to 6
              collect
              (make-example
               (list (+ (first center) (/ offset 30d0))
                     (+ (second center) (/ (mod (* offset offset) 5) 40d0)))
               class
               '((:a 0d0) (:b 0d0) (:c 0d0))
               '((:a 0.333333333333d0)
                 (:b 0.333333333333d0)
                 (:c 0.333333333334d0))))))

(deftest multiclass-educational-classifiers
  (dolist (algorithm '(:logistic-regression :naive-bayes :decision-tree
                       :random-forest :linear-svm :gradient-boosting
                       :neural-network))
    (let* ((dataset (multiclass-clusters))
           (model (fit-classifier algorithm dataset :seed 19
                                                    :iterations 400))
           (correct
             (count-if
              #'identity
              (mapcar
               (lambda (example)
                 (equal (example-label example)
                        (predict-class model (example-features example))))
               dataset)))
           (accuracy (/ correct (coerce (length dataset) 'double-float))))
      (check (>= accuracy 0.7d0)
             "~A failed multiclass learning: ~,3F." algorithm accuracy))))

(deftest safe-model-round-trip
  (let* ((model (fit-classifier :logistic-regression
                                (separable-dataset)
                                :iterations 50))
         (path (merge-pathnames
                (format nil "calibration-model-~D.json" (get-universal-time))
                (uiop:temporary-directory))))
    (save-model model path)
    (let ((loaded (load-model path)))
      (check (and (getf loaded :parameters)
                  (every #'numberp
                         (second (first (getf loaded :parameters)))))
             "Loaded model parameters are malformed: ~S" loaded)
      (check (equal (predict-class model '(2d0 1d0))
                    (predict-class loaded '(2d0 1d0)))
             "Loaded model changed its prediction."))
    (with-open-file (stream path :direction :output :if-exists :supersede)
      (write-string "{\"algorithm\": [not valid}" stream))
    (check (signals-error (load-model path))
           "Malformed model JSON must be rejected.")))

(deftest classifier-experiment-pipeline
  (dolist (calibrator '(:none :platt :isotonic :temperature
                        :histogram-equal-width :histogram-equal-frequency))
    (let ((result
            (run-classifier-experiment
             :loan :classifier :logistic-regression
             :calibrator calibrator :count 90 :bins 6 :seed 31
             :iterations 80)))
      (check (eq :completed (getf result :status))
             "~A experiment did not complete." calibrator)
      (check (= 3 (length (getf result :split-counts)))
             "Experiment did not record all three split counts.")
      (check (= 3 (/ (length (getf result :split-indices)) 2))
             "Experiment did not persist exact split indices.")
      (check (numberp (getf (getf result :baseline-metrics) :accuracy))
             "Missing baseline accuracy.")
      (check (numberp (getf (getf result :calibrated-metrics) :log-loss))
             "Missing calibrated log-loss.")
      (check (getf result :reliability)
             "Experiment did not return reliability points.")
      (check (getf result :confusion-matrix)
             "Experiment did not return a confusion matrix."))))

(deftest configurable-cli-contract
  (let ((options
          (parse-cli-arguments
           '("--scenario" "fraud"
             "--classifier" "random-forest"
             "--calibrator" "temperature"
             "--bins" "12"
             "--ratios" "0.5,0.25,0.25"
             "--seed" "99"
             "--count" "300"
             "--iterations" "40"
             "--output" "reports/"
             "--format" "json"))))
    (check (eq :fraud (getf options :scenario)) "CLI scenario was not parsed.")
    (check (eq :random-forest (getf options :classifier))
           "CLI classifier was not parsed.")
    (check (= 12 (getf options :bins)) "CLI bins were not parsed.")
    (check (equal '(0.5d0 0.25d0 0.25d0) (getf options :ratios))
           "CLI ratios were not parsed.")
    (check (eq :json (getf options :format)) "CLI format was not parsed."))
  (check (signals-error (parse-cli-arguments '("--bins" "zero")))
         "CLI must reject invalid numeric values."))

(format t "~&Running ~D tests...~%" (length *tests*))
(dolist (test (reverse *tests*))
  (handler-case
      (progn
        (funcall (cdr test))
        (format t "PASS ~A~%" (car test)))
    (error (condition)
      (incf *failures*)
      (format t "FAIL ~A: ~A~%" (car test) condition))))

(format t "~&~D passed; ~D failed.~%"
        (- (length *tests*) *failures*)
        *failures*)
(let ((coverage-package (find-package "SB-COVER")))
  (when coverage-package
    (let ((report (find-symbol "REPORT" coverage-package))
          (directory (merge-pathnames "calibration-coverage/"
                                      (uiop:temporary-directory))))
      (funcall (symbol-function report) directory)
      (format t "Coverage report written to ~A~%" directory))))
(uiop:quit (if (zerop *failures*) 0 1))
