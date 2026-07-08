(in-package #:calibration-classifiers)

;; The model serializer deliberately implements a small JSON subset instead of
;; using READ. Uploaded model files can therefore never execute Lisp reader
;; macros or arbitrary code.

(defun write-json-string (value stream)
  (write-char #\" stream)
  (loop for character across value
        do (case character
             (#\" (write-string "\\\"" stream))
             (#\\ (write-string "\\\\" stream))
             (#\Newline (write-string "\\n" stream))
             (#\Return (write-string "\\r" stream))
             (#\Tab (write-string "\\t" stream))
             (otherwise (write-char character stream))))
  (write-char #\" stream))

(defun write-json-value (value stream)
  (cond
    ((null value) (write-string "null" stream))
    ((eq value t) (write-string "true" stream))
    ((integerp value) (format stream "~D" value))
    ((realp value)
     ;; Common Lisp prints double exponents with D; JSON requires E.
     (write-string
      (substitute #\e #\d
                  (string-downcase
                   (format nil "~,17E" (coerce value 'double-float))))
      stream))
    ((stringp value) (write-json-string value stream))
    ((symbolp value)
     (write-string "{\"$symbol\":" stream)
     (write-json-string (symbol-name value) stream)
     (write-char #\} stream))
    ((listp value)
     (write-char #\[ stream)
     (loop for item in value
           for first = t then nil
           unless first do (write-char #\, stream)
           do (write-json-value item stream))
     (write-char #\] stream))
    (t (error "Model contains a value that cannot be serialized: ~S." value))))

(defun parse-json-number-token (token)
  (let* ((exponent-position
           (or (position #\e token :test #'char-equal)
               (length token)))
         (mantissa (subseq token 0 exponent-position))
         (exponent
           (if (< exponent-position (length token))
               (parse-integer token :start (1+ exponent-position)
                                    :junk-allowed nil)
               0))
         (negative (and (> (length mantissa) 0)
                        (char= (char mantissa 0) #\-)))
         (unsigned (if negative (subseq mantissa 1) mantissa))
         (dot (position #\. unsigned))
         (integer-part
           (parse-integer (if dot (subseq unsigned 0 dot) unsigned)
                          :junk-allowed nil))
         (fraction-text (and dot (subseq unsigned (1+ dot))))
         (fraction
           (if (and fraction-text (> (length fraction-text) 0))
               (/ (parse-integer fraction-text :junk-allowed nil)
                  (expt 10d0 (length fraction-text)))
               0d0))
         (number (* (if negative -1d0 1d0)
                    (+ integer-part fraction)
                    (expt 10d0 exponent))))
    (if (and (null dot) (zerop exponent))
        (truncate number)
        number)))

(defun parse-json-text (text)
  (let ((position 0)
        (length (length text)))
    (labels
        ((skip-space ()
           (loop while (and (< position length)
                            (member (char text position)
                                    '(#\Space #\Tab #\Return #\Newline)))
                 do (incf position)))
         (peek ()
           (skip-space)
           (and (< position length) (char text position)))
         (consume (expected)
           (skip-space)
           (unless (and (< position length)
                        (char= (char text position) expected))
             (error "Expected JSON character ~C at offset ~D."
                    expected position))
           (incf position))
         (parse-string ()
           (consume #\")
           (with-output-to-string (stream)
             (loop
               (when (>= position length)
                 (error "Unterminated JSON string."))
               (let ((character (char text position)))
                 (incf position)
                 (cond
                   ((char= character #\") (return))
                   ((char= character #\\)
                    (when (>= position length)
                      (error "Unterminated JSON escape."))
                    (let ((escaped (char text position)))
                      (incf position)
                      (write-char
                       (case escaped
                         (#\" #\") (#\\ #\\) (#\/ #\/)
                         (#\n #\Newline) (#\r #\Return) (#\t #\Tab)
                         (otherwise
                          (error "Unsupported JSON escape \\~C." escaped)))
                       stream)))
                   (t (write-char character stream)))))))
         (parse-number ()
           (skip-space)
           (let ((start position))
             (loop while (and (< position length)
                              (find (char text position)
                                    "-+0123456789.eE"))
                   do (incf position))
             (when (= start position)
               (error "Expected JSON number at offset ~D." position))
             (parse-json-number-token (subseq text start position))))
         (parse-array ()
           (consume #\[)
           (skip-space)
           (if (eql (peek) #\])
               (progn (incf position) nil)
               (loop
                 collect (parse-value)
                 do (skip-space)
                 when (eql (peek) #\])
                   do (incf position) (loop-finish)
                 do (consume #\,))))
         (parse-object ()
           (consume #\{)
           (let ((key (parse-string)))
             (consume #\:)
             (let ((value (parse-value)))
               (skip-space)
               (consume #\})
               (unless (and (string= key "$symbol") (stringp value))
                 (error "Only tagged symbol objects are allowed in model JSON."))
               (intern (string-upcase value) "KEYWORD"))))
         (parse-literal (literal value)
           (skip-space)
           (unless (and (<= (+ position (length literal)) length)
                        (string= literal text :start2 position
                                              :end2 (+ position
                                                       (length literal))))
             (error "Invalid JSON literal at offset ~D." position))
           (incf position (length literal))
           value)
         (parse-value ()
           (case (peek)
             (#\" (parse-string))
             (#\[ (parse-array))
             (#\{ (parse-object))
             (#\t (parse-literal "true" t))
             (#\f (parse-literal "false" :false))
             (#\n (parse-literal "null" nil))
             (otherwise (parse-number)))))
      (let ((value (parse-value)))
        (skip-space)
        (unless (= position length)
          (error "Unexpected content after the JSON model."))
        value))))

(defun validate-loaded-model (model)
  (unless (and (listp model)
               (= (getf model :model-version) 1)
               (member (getf model :algorithm)
                       '(:logistic-regression :naive-bayes :decision-tree
                         :random-forest :linear-svm :gradient-boosting
                         :neural-network))
               (listp (getf model :classes))
               (> (getf model :feature-count 0) 0)
               (getf model :parameters))
    (error "JSON does not contain a supported calibration classifier model."))
  model)

(defun save-model (model pathname)
  "Safely persist MODEL as JSON using atomic replacement."
  (validate-loaded-model model)
  (let* ((target (pathname pathname))
         (temporary
           (make-pathname :name (format nil "~A.tmp" (or (pathname-name target)
                                                          "model"))
                          :type (pathname-type target)
                          :defaults target)))
    (ensure-directories-exist target)
    (with-open-file (stream temporary :direction :output
                                     :if-exists :supersede
                                     :if-does-not-exist :create)
      (write-json-value model stream)
      (terpri stream))
    (uiop:rename-file-overwriting-target temporary target)
    target))

(defun load-model (pathname)
  "Load and validate model JSON without invoking the Lisp reader."
  (with-open-file (stream pathname :direction :input)
    (let ((text (make-string (file-length stream))))
      (read-sequence text stream)
      (validate-loaded-model (parse-json-text text)))))
