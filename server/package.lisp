(defpackage #:calibration-platform
  (:use #:cl)
  (:import-from #:calibration-classifiers
                #:make-example
                #:run-classifier-experiment
                #:fit-classifier
                #:save-model
                #:load-model)
  (:export
   #:initialize-platform
   #:shutdown-platform
   #:platform-capabilities
   #:create-dataset-from-csv
   #:map-dataset
   #:dataset-preview
   #:list-datasets
   #:enqueue-experiment
   #:get-experiment
   #:list-experiments
   #:list-models
   #:get-model
   #:delete-model
   #:start-server
   #:stop-server))

(defpackage #:calibration-platform/tests
  (:use #:cl #:calibration-platform))
