(in-package #:calibration-platform)

(defparameter *storage-root* nil)
(defparameter *datasets* (make-hash-table :test #'equal))
(defparameter *experiments* (make-hash-table :test #'equal))
(defparameter *models* (make-hash-table :test #'equal))
(defparameter *job-queue* nil)
(defparameter *worker-thread* nil)
(defparameter *stop-worker* nil)
(defparameter *id-counter* 0)
#+sb-thread
(defparameter *state-lock* (sb-thread:make-mutex :name "calibration-platform"))

(defmacro with-state-lock (&body body)
  #+sb-thread `(sb-thread:with-mutex (*state-lock*) ,@body)
  #-sb-thread `(progn ,@body))

(defun platform-capabilities ()
  "Return stable capabilities consumed by the dashboard."
  (list
   :classifiers
   '(:logistic-regression :naive-bayes :decision-tree :random-forest
     :linear-svm :gradient-boosting :neural-network)
   :calibrators
   '(:none :platt :isotonic :temperature
     :histogram-equal-width :histogram-equal-frequency)
   :scenarios '(:loan :triage :fraud)
   :max-upload-bytes (* 10 1024 1024)
   :max-rows 10000
   :default-split '(0.6d0 0.2d0 0.2d0)))

(defun generate-uuid-v4 ()
  "Generate an RFC 4122-shaped local identifier for persisted resources."
  (let ((digits "0123456789abcdef"))
    (labels ((hex (count)
               (coerce (loop repeat count
                             collect (char digits (random 16)))
                       'string)))
      (incf *id-counter*)
      (format nil "~A-~A-4~A-~X~A-~A"
              (hex 8) (hex 4) (hex 3)
              (+ 8 (random 4)) (hex 3) (hex 12)))))

(defun storage-directory (kind)
  (merge-pathnames (format nil "~(~A~)/" kind) *storage-root*))

(defun resource-path (kind id &optional (suffix ".json"))
  (merge-pathnames (format nil "~A~A" id suffix)
                   (storage-directory kind)))

(defun persist-value (value pathname)
  (let ((temporary
          (make-pathname :name (format nil "~A.tmp" (pathname-name pathname))
                         :type (pathname-type pathname)
                         :defaults pathname)))
    (ensure-directories-exist pathname)
    (with-open-file (stream temporary :direction :output
                                     :if-exists :supersede
                                     :if-does-not-exist :create)
      (calibration-classifiers::write-json-value value stream)
      (terpri stream))
    (uiop:rename-file-overwriting-target temporary pathname))
  value)

(defun load-value (pathname)
  (with-open-file (stream pathname :direction :input)
    (let ((text (make-string (file-length stream))))
      (read-sequence text stream)
      (calibration-classifiers::parse-json-text text))))

(defun load-resource-directory (kind table)
  (clrhash table)
  (dolist (path (directory (merge-pathnames "*.json"
                                              (storage-directory kind))))
    (handler-case
        (let ((resource (load-value path)))
          (setf (gethash (getf resource :id) table) resource))
      (error (condition)
        (format *error-output* "Skipping invalid resource ~A: ~A~%"
                path condition)))))

(defun parse-csv-line (line)
  (let ((fields nil)
        (field (make-array 16 :element-type 'character
                             :adjustable t :fill-pointer 0))
        (quoted nil)
        (index 0))
    (labels ((finish-field ()
               (push (string-right-trim
                      '(#\Return)
                      (coerce (subseq field 0 (fill-pointer field)) 'string))
                     fields)
               (setf (fill-pointer field) 0)))
      (loop while (< index (length line))
            for character = (char line index)
            do (cond
                 ((char= character #\")
                  (if (and quoted (< (1+ index) (length line))
                           (char= (char line (1+ index)) #\"))
                      (progn (vector-push-extend #\" field) (incf index))
                      (setf quoted (not quoted))))
                 ((and (char= character #\,) (not quoted))
                  (finish-field))
                 (t (vector-push-extend character field)))
               (incf index))
      (when quoted (error "CSV row has an unterminated quoted field."))
      (finish-field)
      (nreverse fields))))

(defun parse-csv-file (pathname)
  (when (> (with-open-file (stream pathname :direction :input)
             (file-length stream))
           (getf (platform-capabilities) :max-upload-bytes))
    (error "CSV upload exceeds the 10 MB limit."))
  (with-open-file (stream pathname :direction :input)
    (let ((header-line (read-line stream nil nil)))
      (unless header-line (error "CSV file is empty."))
      (let ((columns (parse-csv-line header-line))
            (rows nil))
        (loop for line = (read-line stream nil nil)
              while line
              unless (zerop (length line))
                do (push (parse-csv-line line) rows)
                   (when (> (length rows)
                            (getf (platform-capabilities) :max-rows))
                     (error "CSV upload exceeds the 10,000 row limit."))
              finally
                 (unless rows (error "CSV file contains no data rows.")))
        (setf rows (nreverse rows))
        (unless (every (lambda (row) (= (length row) (length columns))) rows)
          (error "Every CSV row must have the same number of columns."))
        (values columns rows)))))

(defun public-dataset (dataset)
  (loop for (key value) on dataset by #'cddr
        unless (member key '(:rows :examples))
          append (list key value)))

(defun create-dataset-from-csv (pathname original-name)
  "Validate and persist a CSV upload, returning its dataset resource."
  (unless (string-equal "csv" (or (pathname-type original-name) ""))
    (error "Only CSV uploads are supported."))
  (multiple-value-bind (columns rows)
      (parse-csv-file pathname)
    (let* ((id (generate-uuid-v4))
           (dataset
             (list :id id :name original-name :status :unmapped
                   :columns columns :row-count (length rows)
                   :rows rows :created-at (get-universal-time))))
      (with-state-lock
        (setf (gethash id *datasets*) dataset)
        (persist-value dataset (resource-path :datasets id)))
      (public-dataset dataset))))

(defun require-dataset (id)
  (or (gethash id *datasets*)
      (error "Dataset ~A was not found." id)))

(defun column-index (column columns)
  (or (position column columns :test #'string=)
      (error "Column ~A was not found." column)))

(defun parse-feature-number (text row column)
  (handler-case
      (let ((number
              (calibration-classifiers::parse-json-number-token text)))
        (unless (realp number) (error "not real"))
        (coerce number 'double-float))
    (error ()
      (error "Row ~D column ~A must contain a finite numeric value."
             row column))))

(defun parse-label (text)
  (handler-case
      (parse-integer text :junk-allowed nil)
    (error () text)))

(defun map-dataset
    (id &key label-column feature-columns score-column probability-column)
  "Apply a CSV column mapping and persist validated list-based examples."
  (let* ((dataset (require-dataset id))
         (columns (getf dataset :columns))
         (label-index (column-index label-column columns))
         (feature-indices
           (mapcar (lambda (column) (column-index column columns))
                   feature-columns))
         (score-index (and score-column (column-index score-column columns)))
         (probability-index
           (and probability-column
                (column-index probability-column columns))))
    (unless feature-indices (error "At least one feature column is required."))
    (let ((examples
            (loop for row in (getf dataset :rows)
                  for row-number from 2
                  for features =
                    (mapcar
                     (lambda (index column)
                       (parse-feature-number (nth index row)
                                             row-number column))
                     feature-indices feature-columns)
                  for label = (parse-label (nth label-index row))
                  for score =
                    (if score-index
                        (parse-feature-number
                         (nth score-index row) row-number score-column)
                        0d0)
                  for probability =
                    (if probability-index
                        (parse-feature-number
                         (nth probability-index row)
                         row-number probability-column)
                        0.5d0)
                  collect (make-example features label score probability))))
      (unless (> (length (remove-duplicates
                          (mapcar #'calibration-classifiers:example-label
                                  examples)
                          :test #'equal))
                 1)
        (error "Mapped data must contain at least two classes."))
      (setf (getf dataset :status) :ready
            (getf dataset :mapping)
            (list :label-column label-column
                  :feature-columns feature-columns
                  :score-column score-column
                  :probability-column probability-column)
            (getf dataset :examples) examples)
      (with-state-lock
        (setf (gethash id *datasets*) dataset)
        (persist-value dataset (resource-path :datasets id)))
      (public-dataset dataset))))

(defun dataset-preview (id)
  (let ((dataset (require-dataset id)))
    (list :id id :columns (getf dataset :columns)
          :row-count (getf dataset :row-count)
          :rows (subseq (getf dataset :rows)
                        0 (min 5 (length (getf dataset :rows))))
          :mapping (getf dataset :mapping)
          :status (getf dataset :status))))

(defun list-datasets ()
  (sort (loop for value being the hash-values of *datasets*
              collect (public-dataset value))
        #'> :key (lambda (resource) (getf resource :created-at))))

(defun persist-experiment (experiment)
  (setf (gethash (getf experiment :id) *experiments*) experiment)
  (persist-value experiment
                 (resource-path :experiments (getf experiment :id))))

(defun enqueue-experiment (configuration)
  "Queue an experiment and return its persistent job resource."
  (let* ((id (generate-uuid-v4))
         (experiment
           (list :id id :status :queued :configuration configuration
                 :created-at (get-universal-time))))
    (with-state-lock
      (persist-experiment experiment)
      (setf *job-queue* (nconc *job-queue* (list id))))
    experiment))

(defun get-experiment (id)
  (or (gethash id *experiments*)
      (error "Experiment ~A was not found." id)))

(defun list-experiments ()
  (sort (loop for value being the hash-values of *experiments*
              collect value)
        #'> :key (lambda (resource) (getf resource :created-at))))

(defun persist-completed-model (experiment-id model configuration)
  (let ((metadata
          (list :id experiment-id
                :algorithm (getf model :algorithm)
                :classes (getf model :classes)
                :feature-count (getf model :feature-count)
                :configuration configuration
                :created-at (get-universal-time))))
    (save-model model (resource-path :models experiment-id ".model.json"))
    (setf (gethash experiment-id *models*) metadata)
    (persist-value metadata (resource-path :models experiment-id))
    metadata))

(defun process-experiment (id)
  (let* ((experiment (get-experiment id))
         (configuration (getf experiment :configuration)))
    (setf (getf experiment :status) :running
          (getf experiment :started-at) (get-universal-time))
    (persist-experiment experiment)
    (handler-case
        (let* ((dataset-id (getf configuration :dataset-id))
               (dataset (and dataset-id (require-dataset dataset-id)))
               (result
                 (if dataset
                     (run-classifier-experiment
                      nil :dataset (getf dataset :examples)
                      :classifier (getf configuration :classifier)
                      :calibrator (getf configuration :calibrator)
                      :bins (or (getf configuration :bins) 10)
                      :seed (or (getf configuration :seed) 2402313)
                      :ratios (or (getf configuration :ratios)
                                  '(0.6d0 0.2d0 0.2d0))
                      :iterations (or (getf configuration :iterations) 200))
                     (run-classifier-experiment
                      (getf configuration :scenario)
                      :count (or (getf configuration :count) 240)
                      :classifier (getf configuration :classifier)
                      :calibrator (getf configuration :calibrator)
                      :bins (or (getf configuration :bins) 10)
                      :seed (or (getf configuration :seed) 2402313)
                      :ratios (or (getf configuration :ratios)
                                  '(0.6d0 0.2d0 0.2d0))
                      :iterations (or (getf configuration :iterations) 200))))
               (model (getf result :model)))
          (persist-completed-model id model configuration)
          (remf result :model)
          (setf (getf experiment :status) :completed
                (getf experiment :result) result
                (getf experiment :completed-at) (get-universal-time))
          (persist-experiment experiment))
      (error (condition)
        (setf (getf experiment :status) :failed
              (getf experiment :error) (princ-to-string condition)
              (getf experiment :completed-at) (get-universal-time))
        (persist-experiment experiment)))))

(defun worker-loop ()
  (loop until *stop-worker*
        for id = (with-state-lock
                   (when *job-queue* (pop *job-queue*)))
        if id do (process-experiment id)
        else do (sleep 0.05)))

(defun start-worker ()
  (unless *worker-thread*
    (setf *stop-worker* nil
          *worker-thread*
          #+sb-thread
          (sb-thread:make-thread #'worker-loop
                                 :name "calibration-experiment-worker")
          #-sb-thread
          (error "The experiment worker requires thread support."))))

(defun initialize-platform (storage-root &key (start-worker t))
  "Initialize persistent storage and optionally start the local worker."
  (shutdown-platform)
  (setf *storage-root* (uiop:ensure-directory-pathname storage-root)
        *job-queue* nil)
  (dolist (kind '(:datasets :experiments :models))
    (ensure-directories-exist
     (merge-pathnames "resource.json" (storage-directory kind))))
  (load-resource-directory :datasets *datasets*)
  (load-resource-directory :experiments *experiments*)
  ;; Model binaries use .model.json; only metadata files have a plain .json
  ;; suffix and are admitted into the model listing.
  (clrhash *models*)
  (dolist (path (directory (merge-pathnames "*.json"
                                              (storage-directory :models))))
    (unless (search ".model.json" (namestring path) :from-end t)
      (let ((metadata (load-value path)))
        (setf (gethash (getf metadata :id) *models*) metadata))))
  (maphash
   (lambda (id experiment)
     (when (member (getf experiment :status) '(:queued :running))
       (setf (getf experiment :status) :queued)
       (push id *job-queue*)))
   *experiments*)
  (when start-worker (start-worker))
  t)

(defun shutdown-platform ()
  (when *worker-thread*
    (setf *stop-worker* t)
    #+sb-thread (sb-thread:join-thread *worker-thread*)
    (setf *worker-thread* nil))
  t)

(defun list-models ()
  (sort (loop for value being the hash-values of *models*
              collect value)
        #'> :key (lambda (resource) (getf resource :created-at))))

(defun get-model (id)
  (unless (gethash id *models*)
    (error "Model ~A was not found." id))
  (load-model (resource-path :models id ".model.json")))

(defun delete-model (id)
  (unless (gethash id *models*)
    (error "Model ~A was not found." id))
  (dolist (path (list (resource-path :models id)
                      (resource-path :models id ".model.json")))
    (when (probe-file path) (delete-file path)))
  (remhash id *models*)
  t)
