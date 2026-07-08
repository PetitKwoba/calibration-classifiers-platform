(in-package #:calibration-classifiers)

(defun replace-example-probabilities (examples probabilities)
  (unless (= (length examples) (length probabilities))
    (error "Example and probability counts differ."))
  (mapcar (lambda (example probability)
            (make-example (example-features example)
                          (example-label example)
                          (example-score example)
                          probability))
          examples probabilities))

(defun make-method-result (scenario method examples bins)
  (let ((pairs (probability-label-pairs examples)))
    (list :scenario scenario
          :method method
          :ece (compute-ece pairs :bins bins)
          :mce (compute-mce pairs :bins bins)
          :brier (compute-brier pairs)
          :log-loss (compute-log-loss pairs)
          :reliability (compute-reliability-points pairs :bins bins))))

(defun run-experiment (scenario &key (count 240) (bins 10))
  "Run baseline, Platt, and isotonic evaluation for one SCENARIO."
  (multiple-value-bind (calibration evaluation)
      (split-dataset (make-scenario-dataset scenario :count count))
    (let* ((scores (mapcar #'example-score evaluation))
           (platt-model (fit-logistic-calibrator calibration))
           (isotonic-model (isotonic-fit calibration))
           (platt-examples
             (replace-example-probabilities
              evaluation (calibrate-probabilities platt-model scores)))
           (isotonic-examples
             (replace-example-probabilities
              evaluation (isotonic-calibrate isotonic-model scores))))
      (list (make-method-result scenario :baseline evaluation bins)
            (make-method-result scenario :platt platt-examples bins)
            (make-method-result scenario :isotonic isotonic-examples bins)))))

(defun scenario-name (scenario)
  (string-downcase (symbol-name scenario)))

(defun write-summary-report (scenario results output-directory)
  (let ((path (merge-pathnames
               (format nil "~A-summary.csv" (scenario-name scenario))
               output-directory)))
    (with-open-file (stream path :direction :output :if-exists :supersede
                                 :if-does-not-exist :create)
      (format stream "scenario,method,ece,mce,brier,log_loss~%")
      (dolist (result results)
        (format stream "~A,~A,~,10F,~,10F,~,10F,~,10F~%"
                (scenario-name (getf result :scenario))
                (scenario-name (getf result :method))
                (getf result :ece)
                (getf result :mce)
                (getf result :brier)
                (getf result :log-loss))))
    path))

(defun write-reliability-report (scenario results output-directory)
  (let ((path (merge-pathnames
               (format nil "~A-reliability.csv" (scenario-name scenario))
               output-directory)))
    (with-open-file (stream path :direction :output :if-exists :supersede
                                 :if-does-not-exist :create)
      (format stream "scenario,method,bin,confidence,accuracy~%")
      (dolist (result results)
        (loop for point in (getf result :reliability)
              for bin from 1
              do (format stream "~A,~A,~D,~,10F,~,10F~%"
                         (scenario-name (getf result :scenario))
                         (scenario-name (getf result :method))
                         bin (first point) (second point)))))
    path))

(defun write-experiment-reports (results output-directory)
  "Write per-scenario summary and reliability CSV files."
  (let ((directory (uiop:ensure-directory-pathname output-directory)))
    (ensure-directories-exist (merge-pathnames "report.csv" directory))
    (dolist (scenario '(:loan :triage :fraud))
      (let ((scenario-results
              (remove-if-not (lambda (result)
                               (eq scenario (getf result :scenario)))
                             results)))
        (write-summary-report scenario scenario-results directory)
        (write-reliability-report scenario scenario-results directory))))
  results)

(defun print-results (results)
  (format t "~&~12A ~10A ~10A ~10A ~10A ~10A~%"
          "Scenario" "Method" "ECE" "MCE" "Brier" "Log-loss")
  (dolist (result results)
    (format t "~12A ~10A ~10,5F ~10,5F ~10,5F ~10,5F~%"
            (scenario-name (getf result :scenario))
            (scenario-name (getf result :method))
            (getf result :ece)
            (getf result :mce)
            (getf result :brier)
            (getf result :log-loss))))

(defun run-all-experiments
    (&key (count 240) (bins 10) (output-directory nil))
  "Run all Kenyan scenarios, optionally writing CSV reports."
  (let ((results
          (loop for scenario in '(:loan :triage :fraud)
                append (run-experiment scenario :count count :bins bins))))
    (print-results results)
    (when output-directory
      (write-experiment-reports results output-directory))
    results))

(defun main (&optional (output-directory #P"output/"))
  "Run the complete demonstration and write reports to OUTPUT-DIRECTORY."
  (format t "~&Common Lisp Classifier Calibration Toolkit~%")
  (run-all-experiments :output-directory output-directory)
  (format t "~&Reports written to ~A~%" (truename output-directory)))
