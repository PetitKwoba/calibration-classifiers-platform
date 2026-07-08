(asdf:defsystem "calibration-platform"
  :description "HTTP API and persistent job service for the calibration toolkit."
  :version "1.0.0"
  :depends-on ("calibration-classifiers")
  :serial t
  :components ((:file "server/package")
               (:file "server/service")))

(asdf:defsystem "calibration-platform/http"
  :description "Versioned HTTP adapter for the calibration platform."
  :version "1.0.0"
  :depends-on ("calibration-platform"
               "hunchentoot"
               "easy-routes"
               "yason"
               "cl-csv"
               "bordeaux-threads")
  :serial t
  :components ((:file "server/http-package")))
