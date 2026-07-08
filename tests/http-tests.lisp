(require :asdf)

(let* ((script-directory (uiop:pathname-directory-pathname *load-truename*))
       (project-directory (uiop:pathname-parent-directory-pathname script-directory)))
  (asdf:load-asd (merge-pathnames "calibration-classifiers.asd" project-directory))
  (asdf:load-asd (merge-pathnames "calibration-platform.asd" project-directory))
  (asdf:load-system "calibration-platform/http"))

(defpackage #:calibration-platform/http-tests
  (:use #:cl))
(in-package #:calibration-platform/http-tests)

(defvar *failures* 0)

(defun check (condition message)
  (unless condition (error "~A" message)))

(defun parse-json (text)
  (yason:parse text))

(defun http-request (method path &key body content-type)
  (let* ((socket (usocket:socket-connect "127.0.0.1" 18981))
         (stream (usocket:socket-stream socket)))
    (unwind-protect
         (progn
           (format stream "~A ~A HTTP/1.1~C~CHost: 127.0.0.1~C~CConnection: close~C~C"
                   method path #\Return #\Newline #\Return #\Newline
                   #\Return #\Newline)
           (when body
             (format stream "Content-Type: ~A~C~CContent-Length: ~D~C~C"
                     content-type #\Return #\Newline (length body)
                     #\Return #\Newline))
           (format stream "~C~C" #\Return #\Newline)
           (when body (write-string body stream))
           (finish-output stream)
           (let* ((status-line (read-line stream))
                  (status (parse-integer status-line :start 9 :end 12)))
             (loop for line = (string-right-trim '(#\Return)
                                                  (read-line stream))
                   until (zerop (length line)))
             (values
              (with-output-to-string (body)
                (loop for line = (read-line stream nil nil)
                      while line
                      do (write-line line body)))
              status)))
      (usocket:socket-close socket))))

(defun http-get (path)
  (http-request "GET" path))

(defun json-data (body)
  (gethash "data" (parse-json body)))

(defun wait-for-completion (id)
  (loop repeat 300
        do (multiple-value-bind (body status)
               (http-get (format nil "/api/v1/experiments/~A" id))
             (check (= status 200) "Experiment polling failed.")
             (let ((experiment (json-data body)))
               (when (member (gethash "status" experiment)
                             '("completed" "failed") :test #'string=)
                 (return experiment))))
           (sleep 0.05)
        finally (error "Experiment did not complete before timeout.")))

(let ((storage (merge-pathnames "calibration-http-tests/"
                                (uiop:temporary-directory))))
  (calibration-platform:initialize-platform storage)
  (calibration-platform:start-server :port 18981)
  (unwind-protect
       (progn
         (sleep 0.2)
         (multiple-value-bind (body status)
             (http-get "/api/v1/health")
           (handler-case
               (progn
                 (check (= 200 status) "Health endpoint returned wrong status.")
                 (let ((json (parse-json body)))
                   (check (string= "ok" (gethash "status"
                                                 (gethash "data" json)))
                          "Health response has the wrong envelope."))
                 (format t "PASS HTTP-HEALTH~%"))
             (error (condition)
               (incf *failures*)
               (format t "FAIL HTTP-HEALTH: ~A~%" condition))))
         (multiple-value-bind (body status)
             (http-get "/api/v1/capabilities")
           (handler-case
               (progn
                 (check (= 200 status)
                        "Capabilities endpoint returned wrong status.")
                 (let* ((json (parse-json body))
                        (data (gethash "data" json)))
                   (check (= 7 (length (gethash "classifiers" data)))
                          "HTTP capabilities omitted classifiers.")
                   (check (= 6 (length (gethash "calibrators" data)))
                          "HTTP capabilities must expose calibrators as an array."))
                 (format t "PASS HTTP-CAPABILITIES~%"))
             (error (condition)
               (incf *failures*)
               (format t "FAIL HTTP-CAPABILITIES: ~A~%" condition))))
         (handler-case
             (let* ((boundary "calibration-test-boundary")
                    (csv (uiop:read-file-string
                          #P"frontend/e2e/fixtures/loans.csv"))
                    (multipart
                      (format nil
                              "--~A~C~CContent-Disposition: form-data; name=\"file\"; filename=\"loans.csv\"~C~CContent-Type: text/csv~C~C~C~C~A~C~C--~A--~C~C"
                              boundary #\Return #\Newline #\Return #\Newline
                              #\Return #\Newline #\Return #\Newline csv
                              #\Return #\Newline boundary #\Return #\Newline)))
               (multiple-value-bind (body status)
                   (http-request
                    "POST" "/api/v1/datasets"
                    :body multipart
                    :content-type
                    (format nil "multipart/form-data; boundary=~A" boundary))
                 (check (= status 201) "Dataset upload did not return 201.")
                 (let* ((dataset (json-data body))
                        (id (gethash "id" dataset)))
                   (multiple-value-bind (preview-body preview-status)
                       (http-get (format nil "/api/v1/datasets/~A/preview" id))
                     (check (= preview-status 200) "Dataset preview failed.")
                     (check (= 20 (gethash "row_count"
                                           (json-data preview-body)))
                            "Dataset preview returned the wrong row count."))
                   (multiple-value-bind (mapping-body mapping-status)
                       (http-request
                        "PATCH" (format nil "/api/v1/datasets/~A/mapping" id)
                        :content-type "application/json"
                        :body
                        "{\"label_column\":\"label\",\"feature_columns\":[\"income\",\"repayment\",\"mobile\",\"debt\",\"distance\"]}")
                     (declare (ignore mapping-body))
                     (check (= mapping-status 200) "Dataset mapping failed."))
                   (multiple-value-bind (datasets-body datasets-status)
                       (http-get "/api/v1/datasets")
                     (check (= datasets-status 200) "Dataset listing failed.")
                     (check (= 1 (length (json-data datasets-body)))
                            "Uploaded dataset was not listed."))))
               (format t "PASS HTTP-DATASET-WORKFLOW~%"))
           (error (condition)
             (incf *failures*)
             (format t "FAIL HTTP-DATASET-WORKFLOW: ~A~%" condition)))
         (handler-case
             (progn
               (multiple-value-bind (body status)
                 (http-request
                  "POST" "/api/v1/experiments"
                  :content-type "application/json"
                  :body
                  "{\"scenario\":\"loan\",\"classifier\":\"logistic_regression\",\"calibrator\":\"platt\",\"bins\":5,\"count\":90,\"iterations\":60,\"seed\":7}")
               (check (= status 202) "Experiment creation did not return 202.")
               (let* ((queued (json-data body))
                      (id (gethash "id" queued))
                      (completed (wait-for-completion id)))
                 (check (string= "completed" (gethash "status" completed))
                        (format nil "Experiment failed: ~A"
                                (gethash "error" completed)))
                 (multiple-value-bind (report report-status)
                     (http-get
                      (format nil "/api/v1/experiments/~A/reports?format=csv" id))
                   (check (= report-status 200) "CSV report download failed.")
                   (check (search "method,accuracy" report)
                          "CSV report has the wrong content."))
                 (multiple-value-bind (report report-status)
                     (http-get
                      (format nil "/api/v1/experiments/~A/reports?format=json" id))
                   (check (= report-status 200) "JSON report download failed.")
                   (check (gethash "calibrated_metrics" (json-data report))
                          "JSON report omitted calibrated metrics."))
                 (multiple-value-bind (experiments experiments-status)
                     (http-get "/api/v1/experiments")
                   (check (= experiments-status 200) "Experiment listing failed.")
                   (check (= 1 (length (json-data experiments)))
                          "Completed experiment was not listed."))
                 (multiple-value-bind (models models-status)
                     (http-get "/api/v1/models")
                   (check (= models-status 200) "Model listing failed.")
                   (check (= 1 (length (json-data models)))
                          "Completed model was not listed."))
                 (multiple-value-bind (model model-status)
                     (http-get (format nil "/api/v1/models/~A" id))
                   (declare (ignore model))
                   (check (= model-status 200) "Model inspection failed."))
                 (multiple-value-bind (model model-status)
                     (http-get (format nil "/api/v1/models/~A/download" id))
                   (check (= model-status 200) "Model download failed.")
                   (check (search "MODEL-VERSION" model)
                          "Downloaded model is malformed."))
                 (multiple-value-bind (deleted delete-status)
                     (http-request "DELETE" (format nil "/api/v1/models/~A" id))
                   (declare (ignore deleted))
                   (check (= delete-status 204) "Model deletion failed."))))
               (format t "PASS HTTP-EXPERIMENT-MODEL-WORKFLOW~%"))
           (error (condition)
             (incf *failures*)
             (format t "FAIL HTTP-EXPERIMENT-MODEL-WORKFLOW: ~A~%" condition)))
         (multiple-value-bind (body status)
             (http-get "/api/v1/experiments/not-a-real-id")
           (handler-case
               (progn
                 (check (= status 404) "Unknown resources must return 404.")
                 (check (gethash "error" (parse-json body))
                        "Error response is missing its envelope.")
                 (format t "PASS HTTP-ERROR-CONTRACT~%"))
             (error (condition)
               (incf *failures*)
               (format t "FAIL HTTP-ERROR-CONTRACT: ~A~%" condition))))
         (multiple-value-bind (body status)
             (http-request
              "POST" "/api/v1/experiments"
              :content-type "application/json"
              :body
              "{\"scenario\":\"loan\",\"classifier\":\"not_real\",\"calibrator\":\"platt\"}")
           (handler-case
               (let* ((error-object (gethash "error" (parse-json body)))
                      (details (gethash "details" error-object)))
                 (check (= status 422) "Invalid configuration must return 422.")
                 (check (and details
                             (string= "classifier"
                                      (gethash "field" (first details))))
                        "Validation response lacks field-level details.")
                 (format t "PASS HTTP-VALIDATION-DETAILS~%"))
             (error (condition)
               (incf *failures*)
               (format t "FAIL HTTP-VALIDATION-DETAILS: ~A~%" condition)))))
    (calibration-platform:stop-server)
    (calibration-platform:shutdown-platform)))

(uiop:quit (if (zerop *failures*) 0 1))
