(require :asdf)

(defparameter *project-directory*
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-directory-pathname *load-truename*)))

(let ((quicklisp
        (or (uiop:getenv "QUICKLISP_SETUP")
            (and (probe-file #P"/opt/quicklisp/setup.lisp")
                 "/opt/quicklisp/setup.lisp"))))
  (when quicklisp (load quicklisp)))

(asdf:load-asd
 (merge-pathnames "calibration-classifiers.asd" *project-directory*))
(asdf:load-asd
 (merge-pathnames "calibration-platform.asd" *project-directory*))
(asdf:load-system "calibration-platform/http")

(let ((storage (or (uiop:getenv "CALIBRATION_STORAGE") "/data/"))
      (port (parse-integer (or (uiop:getenv "PORT") "8080"))))
  (calibration-platform:initialize-platform storage)
  (calibration-platform:start-server :port port)
  (format t "Calibration Platform API listening on port ~D.~%" port)
  (finish-output)
  (loop (sleep 3600)))
