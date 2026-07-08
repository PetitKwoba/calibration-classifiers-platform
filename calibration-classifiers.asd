(asdf:defsystem "calibration-classifiers"
  :description "Dependency-free classifier calibration toolkit."
  :version "1.0.0"
  :serial t
  :components ((:file "src/package")
               (:file "src/core")
               (:file "src/data")
               (:file "src/calibration")
               (:file "src/advanced-calibration")
               (:file "src/classifiers")
               (:file "src/persistence")
               (:file "src/experiment")
               (:file "src/cli")
               (:file "src/reporting")))
