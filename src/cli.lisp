(in-package #:calibration-classifiers)

(defun cli-keyword (value)
  (intern (string-upcase (substitute #\- #\_ value)) "KEYWORD"))

(defun cli-integer (value option)
  (handler-case (parse-integer value :junk-allowed nil)
    (error () (error "~A requires an integer, received ~A." option value))))

(defun cli-double (value option)
  (handler-case
      (coerce (parse-json-number-token value) 'double-float)
    (error () (error "~A requires a numeric value, received ~A."
                     option value))))

(defun parse-ratios (value)
  (let ((ratios
          (mapcar (lambda (part) (cli-double part "--ratios"))
                  (uiop:split-string value :separator '(#\,)))))
    (validate-split-ratios ratios)
    ratios))

(defun parse-cli-arguments (arguments)
  "Parse documented command-line options into a property list."
  (let ((options
          (list :scenario :loan :classifier :logistic-regression
                :calibrator :platt :bins 10
                :ratios '(0.6d0 0.2d0 0.2d0)
                :seed 2402313 :count 240 :iterations 200
                :output "output/" :format :csv)))
    (loop while arguments
          for option = (pop arguments)
          do (when (null arguments)
               (error "Missing value for command-line option ~A." option))
             (let ((value (pop arguments)))
               (cond
                 ((string= option "--scenario")
                  (setf (getf options :scenario) (cli-keyword value)))
                 ((string= option "--input")
                  (setf (getf options :input) value))
                 ((string= option "--label-column")
                  (setf (getf options :label-column) value))
                 ((string= option "--feature-columns")
                  (setf (getf options :feature-columns)
                        (uiop:split-string value :separator '(#\,))))
                 ((string= option "--classifier")
                  (setf (getf options :classifier) (cli-keyword value)))
                 ((string= option "--calibrator")
                  (setf (getf options :calibrator) (cli-keyword value)))
                 ((string= option "--bins")
                  (setf (getf options :bins) (cli-integer value option)))
                 ((string= option "--ratios")
                  (setf (getf options :ratios) (parse-ratios value)))
                 ((string= option "--seed")
                  (setf (getf options :seed) (cli-integer value option)))
                 ((string= option "--count")
                  (setf (getf options :count) (cli-integer value option)))
                 ((string= option "--iterations")
                  (setf (getf options :iterations)
                        (cli-integer value option)))
                 ((string= option "--output")
                  (setf (getf options :output) value))
                 ((string= option "--format")
                  (let ((format (cli-keyword value)))
                    (unless (member format '(:csv :json))
                      (error "--format must be csv or json."))
                    (setf (getf options :format) format)))
                 (t (error "Unknown command-line option ~A." option)))))
    options))

(defun cli-csv-line (line)
  (let ((fields nil)
        (current (make-array 16 :element-type 'character
                               :adjustable t :fill-pointer 0))
        (quoted nil))
    (labels ((finish ()
               (push (coerce (subseq current 0 (fill-pointer current))
                             'string)
                     fields)
               (setf (fill-pointer current) 0)))
      (loop for index below (length line)
            for character = (char line index)
            do (cond
                 ((char= character #\") (setf quoted (not quoted)))
                 ((and (char= character #\,) (not quoted)) (finish))
                 (t (vector-push-extend character current))))
      (when quoted (error "CSV contains an unterminated quoted field."))
      (finish)
      (nreverse fields))))

(defun cli-load-dataset (pathname label-column feature-columns)
  (unless (and label-column feature-columns)
    (error "--input requires --label-column and --feature-columns."))
  (with-open-file (stream pathname :direction :input)
    (let* ((headers (cli-csv-line (or (read-line stream nil nil)
                                      (error "CSV is empty."))))
           (label-index (or (position label-column headers :test #'string=)
                            (error "Label column ~A was not found."
                                   label-column)))
           (feature-indices
             (mapcar
              (lambda (column)
                (or (position column headers :test #'string=)
                    (error "Feature column ~A was not found." column)))
              feature-columns)))
      (loop for line = (read-line stream nil nil)
            while line
            unless (zerop (length line))
              collect
              (let ((row (cli-csv-line line)))
                (make-example
                 (mapcar
                  (lambda (index)
                    (coerce (parse-json-number-token (nth index row))
                            'double-float))
                  feature-indices)
                 (handler-case
                     (parse-integer (nth label-index row) :junk-allowed nil)
                   (error () (nth label-index row)))
                 0d0 0.5d0))))))

(defun write-cli-result (result output-directory format)
  (let ((directory (uiop:ensure-directory-pathname output-directory)))
    (ensure-directories-exist (merge-pathnames "result" directory))
    (case format
      (:json
       (let ((path (merge-pathnames "experiment.json" directory)))
         (with-open-file (stream path :direction :output
                                      :if-exists :supersede
                                      :if-does-not-exist :create)
           (write-json-value result stream)
           (terpri stream))
         path))
      (:csv
       (let* ((path (merge-pathnames "experiment-summary.csv" directory))
              (baseline (getf result :baseline-metrics))
              (calibrated (getf result :calibrated-metrics)))
         (with-open-file (stream path :direction :output
                                      :if-exists :supersede
                                      :if-does-not-exist :create)
           (format stream "method,accuracy,brier,log_loss~%")
           (dolist (row (list (list "baseline" baseline)
                              (list "calibrated" calibrated)))
             (format stream "~A,~,10F,~,10F,~,10F~%"
                     (first row)
                     (getf (second row) :accuracy)
                     (getf (second row) :brier)
                     (getf (second row) :log-loss))))
         path)))))

(defun run-cli (arguments)
  "Run one configurable classifier experiment from command-line ARGUMENTS."
  (let* ((options (parse-cli-arguments arguments))
         (dataset
           (when (getf options :input)
             (cli-load-dataset
              (getf options :input)
              (getf options :label-column)
              (getf options :feature-columns))))
         (result
           (run-classifier-experiment
            (getf options :scenario)
            :dataset dataset
            :classifier (getf options :classifier)
            :calibrator (getf options :calibrator)
            :bins (getf options :bins)
            :ratios (getf options :ratios)
            :seed (getf options :seed)
            :count (getf options :count)
            :iterations (getf options :iterations)))
         (path
           (write-cli-result result (getf options :output)
                             (getf options :format))))
    (format t "~&Experiment completed. Report written to ~A~%" (truename path))
    result))
