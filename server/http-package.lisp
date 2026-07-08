(in-package #:calibration-platform)

(defparameter *http-acceptor* nil)

(defun json-key-name (key)
  (string-downcase
   (substitute #\_ #\-
               (if (symbolp key) (symbol-name key) (princ-to-string key)))))

(defun plist-shape-p (value)
  (and (listp value)
       (evenp (length value))
       ;; A list such as (:none :platt :isotonic :temperature) is data, not a
       ;; property list. Without this guard, even-length keyword arrays are
       ;; encoded as JSON objects and React pages expecting arrays crash at
       ;; `.map(...)`.
       (not (every #'keywordp value))
       (loop for tail on value by #'cddr
             always (keywordp (first tail)))))

(defun json-ready (value)
  "Convert internal list structures into values Yason encodes predictably."
  (cond
    ((or (null value) (stringp value) (numberp value)) value)
    ((eq value t) t)
    ((symbolp value)
     (string-downcase (substitute #\_ #\- (symbol-name value))))
    ((hash-table-p value) value)
    ((plist-shape-p value)
     (let ((object (make-hash-table :test #'equal)))
       (loop for (key item) on value by #'cddr
             do (setf (gethash (json-key-name key) object)
                      (json-ready item)))
       object))
    ((listp value) (mapcar #'json-ready value))
    (t (princ-to-string value))))

(defun encode-json (value)
  (with-output-to-string (stream)
    (yason:encode (json-ready value) stream)))

(defun success-response (data &key (status 200))
  (setf (hunchentoot:return-code*) status
        (hunchentoot:content-type*) "application/json; charset=utf-8")
  (encode-json (list :data data)))

(defun error-response (status code message &optional details)
  (setf (hunchentoot:return-code*) status
        (hunchentoot:content-type*) "application/json; charset=utf-8")
  (encode-json
   (list :error
         (list :code code :message message
               :details (or details nil)))))

(defun error-status (condition)
  (let ((message (string-downcase (princ-to-string condition))))
    (cond
      ((search "not found" message) 404)
      ((or (search "exceeds" message)
           (search "only csv" message)) 400)
      (t 422))))

(defun condition-details (condition)
  (let* ((message (princ-to-string condition))
         (lower (string-downcase message))
         (field
           (cond
             ((search "classifier" lower) "classifier")
             ((search "calibrator" lower) "calibrator")
             ((search "column" lower) "mapping")
             ((search "csv" lower) "file")
             ((search "dataset" lower) "dataset_id")
             ((search "scenario" lower) "scenario")
             (t "request"))))
    (list (list :field field :message message :code :invalid))))

(defmacro with-api-errors (&body body)
  `(handler-case (progn ,@body)
     (error (condition)
       (let ((status (error-status condition)))
         (error-response status
                         (if (= status 404) "not_found" "validation_error")
                         (princ-to-string condition)
                         (condition-details condition))))))

(defun request-json ()
  (let ((body (hunchentoot:raw-post-data :force-text t)))
    (unless (and body (> (length body) 0))
      (error "A JSON request body is required."))
    (handler-case
        (yason:parse body)
      (error () (error "Request body contains malformed JSON.")))))

(defun json-field (object name &optional default)
  (multiple-value-bind (value present) (gethash name object)
    (if present value default)))

(defun optional-keyword (value)
  (and value (intern (string-upcase (substitute #\- #\_ value)) "KEYWORD")))

(defun experiment-configuration-from-json (object)
  (let ((classifier
          (or (optional-keyword (json-field object "classifier"))
              :logistic-regression))
        (calibrator
          (or (optional-keyword (json-field object "calibrator")) :platt))
        (scenario (optional-keyword (json-field object "scenario"))))
    (unless (member classifier (getf (platform-capabilities) :classifiers))
      (error "Unsupported classifier ~A." classifier))
    (unless (member calibrator (getf (platform-capabilities) :calibrators))
      (error "Unsupported calibrator ~A." calibrator))
    (unless (or (json-field object "dataset_id") scenario)
      (error "Either dataset_id or scenario is required."))
    (list :dataset-id (json-field object "dataset_id")
          :scenario scenario
          :classifier classifier
          :calibrator calibrator
          :bins (or (json-field object "bins") 10)
          :seed (or (json-field object "seed") 2402313)
          :count (or (json-field object "count") 240)
          :iterations (or (json-field object "iterations") 200)
          :ratios (or (json-field object "ratios")
                      '(0.6d0 0.2d0 0.2d0)))))

(easy-routes:defroute api-health
    ("/api/v1/health" :method :get) ()
  (success-response
   (list :status "ok" :service "calibration-platform")))

(easy-routes:defroute api-capabilities
    ("/api/v1/capabilities" :method :get) ()
  (success-response (platform-capabilities)))

(easy-routes:defroute api-datasets
    ("/api/v1/datasets" :method :get) ()
  (success-response (list-datasets)))

(easy-routes:defroute api-create-dataset
    ("/api/v1/datasets" :method :post) ()
  (with-api-errors
    (let ((upload (hunchentoot:post-parameter "file")))
      (unless (and (listp upload) (= 3 (length upload)))
        (error "A multipart CSV field named file is required."))
      (destructuring-bind (path filename content-type) upload
        (declare (ignore content-type))
        (success-response
         (create-dataset-from-csv path filename)
         :status 201)))))

(easy-routes:defroute api-dataset-preview
    ("/api/v1/datasets/:id/preview" :method :get) (&path (id 'string))
  (with-api-errors
    (success-response (dataset-preview id))))

(easy-routes:defroute api-map-dataset
    ("/api/v1/datasets/:id/mapping" :method :patch) (&path (id 'string))
  (with-api-errors
    (let ((body (request-json)))
      (success-response
       (map-dataset
        id
        :label-column (json-field body "label_column")
        :feature-columns (json-field body "feature_columns")
        :score-column (json-field body "score_column")
        :probability-column (json-field body "probability_column"))))))

(easy-routes:defroute api-experiments
    ("/api/v1/experiments" :method :get) ()
  (success-response (list-experiments)))

(easy-routes:defroute api-create-experiment
    ("/api/v1/experiments" :method :post) ()
  (with-api-errors
    (let ((experiment
            (enqueue-experiment
             (experiment-configuration-from-json (request-json)))))
      (setf (hunchentoot:header-out "Location")
            (format nil "/api/v1/experiments/~A" (getf experiment :id)))
      (success-response experiment :status 202))))

(easy-routes:defroute api-experiment
    ("/api/v1/experiments/:id" :method :get) (&path (id 'string))
  (with-api-errors
    (success-response (get-experiment id))))

(defun experiment-csv (experiment)
  (unless (eq :completed (getf experiment :status))
    (error "Experiment is not completed."))
  (let* ((result (getf experiment :result))
         (baseline (getf result :baseline-metrics))
         (calibrated (getf result :calibrated-metrics)))
    (with-output-to-string (stream)
      (format stream "method,accuracy,brier,log_loss~%")
      (format stream "baseline,~,10F,~,10F,~,10F~%"
              (getf baseline :accuracy) (getf baseline :brier)
              (getf baseline :log-loss))
      (format stream "calibrated,~,10F,~,10F,~,10F~%"
              (getf calibrated :accuracy) (getf calibrated :brier)
              (getf calibrated :log-loss)))))

(easy-routes:defroute api-experiment-report
    ("/api/v1/experiments/:id/reports" :method :get)
    (&get format &path (id 'string))
  (with-api-errors
    (let ((experiment (get-experiment id)))
      (if (string-equal (or format "json") "csv")
          (progn
            (setf (hunchentoot:content-type*) "text/csv; charset=utf-8"
                  (hunchentoot:header-out "Content-Disposition")
                  (format nil "attachment; filename=\"experiment-~A.csv\"" id))
            (experiment-csv experiment))
          (success-response (getf experiment :result))))))

(easy-routes:defroute api-models
    ("/api/v1/models" :method :get) ()
  (success-response (list-models)))

(easy-routes:defroute api-model
    ("/api/v1/models/:id" :method :get) (&path (id 'string))
  (with-api-errors
    (let ((metadata
            (find id (list-models) :key (lambda (model) (getf model :id))
                                  :test #'string=)))
      (unless metadata (error "Model ~A was not found." id))
      (success-response metadata))))

(easy-routes:defroute api-download-model
    ("/api/v1/models/:id/download" :method :get) (&path (id 'string))
  (with-api-errors
    ;; GET-MODEL validates the file before it is sent to the client.
    (get-model id)
    (setf (hunchentoot:content-type*) "application/json"
          (hunchentoot:header-out "Content-Disposition")
          (format nil "attachment; filename=\"model-~A.json\"" id))
    (hunchentoot:handle-static-file
     (resource-path :models id ".model.json") "application/json")))

(easy-routes:defroute api-delete-model
    ("/api/v1/models/:id" :method :delete) (&path (id 'string))
  (with-api-errors
    (delete-model id)
    (setf (hunchentoot:return-code*) 204)
    ""))

(defun start-server (&key (port 8080) (address "0.0.0.0"))
  "Start the versioned HTTP API."
  (when *http-acceptor* (stop-server))
  (let ((upload-directory (merge-pathnames "tmp/" *storage-root*)))
    (ensure-directories-exist (merge-pathnames "upload" upload-directory))
    (setf hunchentoot:*tmp-directory* upload-directory))
  (setf *http-acceptor*
        (make-instance 'easy-routes:easy-routes-acceptor
                       :port port :address address))
  (hunchentoot:start *http-acceptor*)
  *http-acceptor*)

(defun stop-server ()
  "Stop the HTTP API if it is running."
  (when *http-acceptor*
    (hunchentoot:stop *http-acceptor*)
    (setf *http-acceptor* nil))
  t)
