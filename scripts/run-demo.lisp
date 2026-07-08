(require :asdf)

;; Resolve the project relative to this script so it works from any directory.
(defparameter *project-directory*
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-directory-pathname *load-truename*)))

(asdf:load-asd
 (merge-pathnames "calibration-classifiers.asd" *project-directory*))
(asdf:load-system "calibration-classifiers")

;; No arguments retains the original three-scenario demonstration.
(let ((arguments (uiop:command-line-arguments)))
  (if arguments
      (calibration-classifiers:run-cli arguments)
      (calibration-classifiers:main
       (merge-pathnames "output/" *project-directory*))))
