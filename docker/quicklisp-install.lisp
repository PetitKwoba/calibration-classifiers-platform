(load "/tmp/quicklisp.lisp")
(quicklisp-quickstart:install :path "/opt/quicklisp/")
(load "/opt/quicklisp/setup.lisp")
(ql:quickload '(:hunchentoot :easy-routes :yason :cl-csv
                :bordeaux-threads))
(quit)
