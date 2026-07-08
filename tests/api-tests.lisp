(require :asdf)

(let* ((script-directory (uiop:pathname-directory-pathname *load-truename*))
       (project-directory (uiop:pathname-parent-directory-pathname script-directory)))
  (asdf:load-asd (merge-pathnames "calibration-classifiers.asd" project-directory))
  (asdf:load-asd (merge-pathnames "calibration-platform.asd" project-directory))
  (asdf:load-system "calibration-platform"))

(in-package #:calibration-platform/tests)

(defvar *tests* nil)
(defvar *failures* 0)

(defmacro deftest (name &body body)
  `(push (cons ',name (lambda () ,@body)) *tests*))

(defun check (condition format-control &rest arguments)
  (unless condition
    (error (apply #'format nil format-control arguments))))

(defmacro signals-error (&body body)
  `(handler-case (progn ,@body nil)
     (error () t)))

(defun temporary-storage ()
  (merge-pathnames
   (format nil "calibration-platform-tests-~D-~D/"
           (get-universal-time) (random 100000))
   (uiop:temporary-directory)))

(defun write-sample-csv (directory)
  (let ((path (merge-pathnames "sample.csv" directory)))
    (ensure-directories-exist path)
    (with-open-file (stream path :direction :output
                                 :if-exists :supersede
                                 :if-does-not-exist :create)
      (format stream "x1,x2,label~%")
      (loop for index from -20 to 20
            do (format stream "~,2F,~,2F,~D~%"
                       (/ index 5d0) (/ index 10d0)
                       (if (minusp index) 0 1))))
    path))

(deftest capabilities-contract
  (let ((capabilities (platform-capabilities)))
    (check (= 7 (length (getf capabilities :classifiers)))
           "Capabilities must expose seven classifiers.")
    (check (member :temperature (getf capabilities :calibrators))
           "Temperature scaling is missing.")
    (check (= (* 10 1024 1024) (getf capabilities :max-upload-bytes))
           "Upload limit differs from the contract.")))

(deftest csv-mapping-and-preview
  (let* ((storage (temporary-storage))
         (csv (write-sample-csv storage)))
    (initialize-platform storage :start-worker nil)
    (let* ((dataset (create-dataset-from-csv csv "borrowers.csv"))
           (id (getf dataset :id)))
      (check (equal '("x1" "x2" "label") (getf dataset :columns))
             "CSV columns were parsed incorrectly.")
      (map-dataset id :label-column "label"
                      :feature-columns '("x1" "x2"))
      (let ((preview (dataset-preview id)))
        (check (= 41 (getf preview :row-count)) "Wrong CSV row count.")
        (check (= 5 (length (getf preview :rows)))
               "Preview must contain five rows.")))
    (shutdown-platform)))

(deftest upload-validation
  (let* ((storage (temporary-storage))
         (invalid (merge-pathnames "invalid.csv" storage))
         (oversized (merge-pathnames "oversized.csv" storage)))
    (ensure-directories-exist invalid)
    (with-open-file (stream invalid :direction :output
                                      :if-exists :supersede
                                      :if-does-not-exist :create)
      (format stream "a,label~%not-a-number,0~%"))
    (initialize-platform storage :start-worker nil)
    (let* ((dataset (create-dataset-from-csv invalid "invalid.csv"))
           (id (getf dataset :id)))
      (check (signals-error
               (map-dataset id :label-column "label"
                               :feature-columns '("a")))
             "Non-numeric feature values must be rejected."))
    (with-open-file (stream oversized :direction :output
                                      :if-exists :supersede
                                      :if-does-not-exist :create)
      (write-string "a,label" stream)
      (loop repeat (+ (* 10 1024 1024) 1)
            do (write-char #\0 stream)))
    (check (signals-error
             (create-dataset-from-csv oversized "oversized.csv"))
           "Uploads larger than 10 MB must be rejected.")
    (shutdown-platform)))

(deftest experiment-job-and-restart
  (let* ((storage (temporary-storage))
         (csv (write-sample-csv storage)))
    (initialize-platform storage)
    (let* ((dataset (create-dataset-from-csv csv "training.csv"))
           (dataset-id (getf dataset :id)))
      (map-dataset dataset-id :label-column "label"
                              :feature-columns '("x1" "x2"))
      (let* ((job (enqueue-experiment
                   (list :dataset-id dataset-id
                         :classifier :logistic-regression
                         :calibrator :platt
                         :bins 5 :seed 12 :iterations 60)))
             (experiment-id (getf job :id))
             (deadline (+ (get-internal-real-time)
                          (* 15 internal-time-units-per-second))))
        (loop for experiment = (get-experiment experiment-id)
              until (member (getf experiment :status)
                            '(:completed :failed))
              do (when (> (get-internal-real-time) deadline)
                   (error "Experiment did not finish before the timeout."))
                 (sleep 0.05))
        (let ((completed (get-experiment experiment-id)))
          (check (eq :completed (getf completed :status))
                 "Experiment failed: ~S" (getf completed :error))
          (check (getf completed :result) "Experiment result was not persisted.")
          (check (= 1 (length (list-models)))
                 "Completed experiment did not persist its model."))
        (shutdown-platform)
        (initialize-platform storage :start-worker nil)
        (check (eq :completed (getf (get-experiment experiment-id) :status))
               "Experiment was not recovered after restart.")
        (let ((model-id (getf (first (list-models)) :id)))
          (check (get-model model-id) "Persisted model cannot be loaded.")
          (delete-model model-id)
          (check (null (list-models)) "Model deletion failed."))))
    (shutdown-platform)))

(format t "~&Running ~D API service tests...~%" (length *tests*))
(dolist (test (reverse *tests*))
  (handler-case
      (progn
        (funcall (cdr test))
        (format t "PASS ~A~%" (car test)))
    (error (condition)
      (incf *failures*)
      (format t "FAIL ~A: ~A~%" (car test) condition))))

(format t "~&~D passed; ~D failed.~%"
        (- (length *tests*) *failures*) *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
