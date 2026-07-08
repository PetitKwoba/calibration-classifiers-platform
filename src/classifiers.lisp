(in-package #:calibration-classifiers)

(defun training-shape (dataset)
  (unless (and (listp dataset) dataset)
    (error "Classifier training requires a non-empty dataset."))
  (mapc #'validate-example dataset)
  (let ((feature-count (length (example-features (first dataset)))))
    (unless (and (> feature-count 0)
                 (every (lambda (example)
                          (and (= feature-count
                                  (length (example-features example)))
                               (every #'realp (example-features example))))
                        dataset))
      (error "Classifier features must be equal-length numeric lists."))
    (values feature-count
            (remove-duplicates (mapcar #'example-label dataset)
                               :test #'equal))))

(defun dot-product (weights features)
  (reduce #'+ (mapcar #'* weights features) :initial-value 0d0))

(defun augmented-features (features)
  (append (mapcar (lambda (value) (coerce value 'double-float)) features)
          '(1d0)))

(defun zero-vector (size)
  (loop repeat size collect 0d0))

(defun linear-score-alist (parameters features)
  (let ((input (augmented-features features)))
    (mapcar (lambda (entry)
              (list (first entry) (dot-product (second entry) input)))
            parameters)))

(defun fit-softmax-regression (dataset classes feature-count iterations learning-rate)
  (let ((parameters
          (mapcar (lambda (class)
                    (list class (zero-vector (1+ feature-count))))
                  classes)))
    (loop repeat iterations
          do (dolist (example dataset)
               (let* ((input (augmented-features (example-features example)))
                      (probabilities
                        (softmax-alist
                         (linear-score-alist parameters
                                             (example-features example)))))
                 (dolist (entry parameters)
                   (let* ((class (first entry))
                          (weights (second entry))
                          (error (- (if (equal class (example-label example))
                                        1d0 0d0)
                                    (alist-value class probabilities))))
                     (setf (second entry)
                           (mapcar (lambda (weight value)
                                     (+ weight (* learning-rate error value)))
                                   weights input)))))))
    parameters))

(defun mean-of-column (examples index)
  (/ (reduce #'+ examples
             :key (lambda (example)
                    (nth index (example-features example))))
     (coerce (length examples) 'double-float)))

(defun variance-of-column (examples index mean)
  (max 1d-6
       (/ (reduce #'+ examples
                  :key (lambda (example)
                         (expt (- (nth index (example-features example)) mean)
                               2))
                  :initial-value 0d0)
          (coerce (length examples) 'double-float))))

(defun fit-naive-bayes (dataset classes feature-count)
  (mapcar
   (lambda (class)
     (let* ((members (remove class dataset :key #'example-label
                                           :test-not #'equal))
            (means (loop for index below feature-count
                         collect (mean-of-column members index)))
            (variances
              (loop for index below feature-count
                    for mean in means
                    collect (variance-of-column members index mean))))
       (list class
             (/ (length members) (coerce (length dataset) 'double-float))
             means variances)))
   classes))

(defun naive-bayes-scores (parameters features)
  (mapcar
   (lambda (entry)
     (destructuring-bind (class prior means variances) entry
       (list
        class
        (+ (log (max prior +probability-epsilon+))
           (loop for value in features
                 for mean in means
                 for variance in variances
                 sum (+ (* -0.5d0 (log (* 2d0 pi variance)))
                        (- (/ (expt (- value mean) 2)
                              (* 2d0 variance)))))))))
   parameters))

(defun class-distribution (dataset classes)
  (let ((count (coerce (length dataset) 'double-float)))
    (mapcar (lambda (class)
              (list class
                    (/ (count class dataset :key #'example-label
                                           :test #'equal)
                       count)))
            classes)))

(defun gini-impurity (dataset classes)
  (if (null dataset)
      0d0
      (- 1d0
         (reduce #'+ (class-distribution dataset classes)
                 :key (lambda (entry) (expt (second entry) 2))))))

(defun candidate-thresholds (dataset feature-index)
  (let ((values
          (sort (remove-duplicates
                 (mapcar (lambda (example)
                           (nth feature-index (example-features example)))
                         dataset)
                 :test #'=)
                #'<)))
    (loop for left in values
          for right in (rest values)
          collect (/ (+ left right) 2d0))))

(defun partition-examples (dataset feature-index threshold)
  (values
   (remove-if-not (lambda (example)
                    (<= (nth feature-index (example-features example))
                        threshold))
                  dataset)
   (remove-if (lambda (example)
                (<= (nth feature-index (example-features example))
                    threshold))
              dataset)))

(defun best-tree-split (dataset classes feature-indices)
  (let ((best nil)
        (best-score most-positive-double-float)
        (total (coerce (length dataset) 'double-float)))
    (dolist (feature-index feature-indices)
      (dolist (threshold (candidate-thresholds dataset feature-index))
        (multiple-value-bind (left right)
            (partition-examples dataset feature-index threshold)
          (when (and left right)
            (let ((score
                    (+ (* (/ (length left) total)
                          (gini-impurity left classes))
                       (* (/ (length right) total)
                          (gini-impurity right classes)))))
              (when (< score best-score)
                (setf best-score score
                      best (list feature-index threshold left right))))))))
    best))

(defun build-decision-tree
    (dataset classes feature-indices depth max-depth min-size)
  (let ((distribution (class-distribution dataset classes)))
    (if (or (>= depth max-depth)
            (<= (length dataset) min-size)
            (= 1 (length (remove-duplicates
                          (mapcar #'example-label dataset) :test #'equal))))
        (list :leaf (maximum-alist-key distribution)
              :distribution distribution)
        (let ((split (best-tree-split dataset classes feature-indices)))
          (if (null split)
              (list :leaf (maximum-alist-key distribution)
                    :distribution distribution)
              (destructuring-bind (feature threshold left right) split
                (list :feature feature
                      :threshold threshold
                      :distribution distribution
                      :left (build-decision-tree
                             left classes feature-indices (1+ depth)
                             max-depth min-size)
                      :right (build-decision-tree
                              right classes feature-indices (1+ depth)
                              max-depth min-size))))))))

(defun tree-leaf (tree features)
  (if (loop for (key value) on tree by #'cddr
            thereis (and (eq key :leaf) (progn value t)))
      tree
      (tree-leaf
       (if (<= (nth (getf tree :feature) features)
               (getf tree :threshold))
           (getf tree :left)
           (getf tree :right))
       features)))

(defun random-feature-indices (feature-count generator)
  (let* ((all (loop for index below feature-count collect index))
         (wanted (max 1 (floor (sqrt feature-count)))))
    (subseq (deterministic-shuffle all generator) 0 wanted)))

(defun bootstrap-sample (dataset generator)
  (loop repeat (length dataset)
        collect (nth (floor (* (funcall generator) (length dataset)))
                     dataset)))

(defun fit-random-forest
    (dataset classes feature-count seed tree-count max-depth)
  (let ((generator (make-deterministic-generator seed)))
    (loop repeat tree-count
          for sample = (bootstrap-sample dataset generator)
          for features = (random-feature-indices feature-count generator)
          collect (build-decision-tree sample classes features 0 max-depth 2))))

(defun average-distributions (distributions classes)
  (mapcar
   (lambda (class)
     (list class
           (/ (reduce #'+ distributions
                      :key (lambda (distribution)
                             (alist-value class distribution)))
              (coerce (length distributions) 'double-float))))
   classes))

(defun fit-linear-svm (dataset classes feature-count iterations learning-rate)
  (let ((parameters
          (mapcar (lambda (class)
                    (list class (zero-vector (1+ feature-count))))
                  classes))
        (regularization 1d-4))
    (loop repeat iterations
          do (dolist (example dataset)
               (let ((input (augmented-features (example-features example))))
                 (dolist (entry parameters)
                   (let* ((target (if (equal (first entry)
                                             (example-label example))
                                      1d0 -1d0))
                          (weights (second entry))
                          (margin (* target (dot-product weights input))))
                     (setf (second entry)
                           (mapcar
                            (lambda (weight value)
                              (let ((shrunk
                                      (* weight
                                         (- 1d0
                                            (* learning-rate
                                               regularization)))))
                                (if (< margin 1d0)
                                    (+ shrunk
                                       (* learning-rate target value))
                                    shrunk)))
                            weights input)))))))
    parameters))

(defun stump-prediction (stump features)
  (let ((base (if (<= (nth (getf stump :feature) features)
                       (getf stump :threshold))
                  1d0 -1d0)))
    (* base (getf stump :polarity))))

(defun best-weighted-stump (dataset class weights feature-count)
  (let ((best nil)
        (best-error most-positive-double-float))
    (loop for feature below feature-count
          do (dolist (threshold (candidate-thresholds dataset feature))
               (dolist (polarity '(1d0 -1d0))
                 (let ((stump (list :feature feature :threshold threshold
                                    :polarity polarity))
                       (error 0d0))
                   (loop for example in dataset
                         for weight in weights
                         for target = (if (equal class
                                                 (example-label example))
                                          1d0 -1d0)
                         unless (= target
                                   (stump-prediction
                                    stump (example-features example)))
                           do (incf error weight))
                   (when (< error best-error)
                     (setf best-error error
                           best stump))))))
    (values best best-error)))

(defun fit-boosted-stumps
    (dataset classes feature-count estimator-count)
  (mapcar
   (lambda (class)
     (let ((weights
             (loop repeat (length dataset)
                   collect (/ 1d0 (length dataset))))
           (ensemble nil))
       (loop repeat estimator-count
             do (multiple-value-bind (stump raw-error)
                    (best-weighted-stump dataset class weights feature-count)
                  (let* ((error (min 0.499999d0 (max 1d-9 raw-error)))
                         (alpha (* 0.5d0 (log (/ (- 1d0 error) error)))))
                    (setf stump (append stump (list :alpha alpha)))
                    (push stump ensemble)
                    (setf weights
                          (loop for example in dataset
                                for weight in weights
                                for target =
                                  (if (equal class (example-label example))
                                      1d0 -1d0)
                                collect
                                (* weight
                                   (exp (- (* alpha target
                                              (stump-prediction
                                               stump
                                               (example-features example))))))))
                    (let ((total (reduce #'+ weights)))
                      (setf weights
                            (mapcar (lambda (weight) (/ weight total))
                                    weights))))))
       (list class (nreverse ensemble))))
   classes))

(defun boosted-scores (parameters features)
  (mapcar
   (lambda (entry)
     (list (first entry)
           (reduce #'+ (second entry)
                   :key (lambda (stump)
                          (* (getf stump :alpha)
                             (stump-prediction stump features)))
                   :initial-value 0d0)))
   parameters))

(defun random-weight-vector (size generator)
  (loop repeat size
        collect (- (* 0.2d0 (funcall generator)) 0.1d0)))

(defun fit-neural-network
    (dataset classes feature-count seed iterations learning-rate hidden-size)
  (let* ((generator (make-deterministic-generator seed))
         (input-weights
           (loop repeat hidden-size
                 collect (random-weight-vector (1+ feature-count) generator)))
         (output-weights
           (mapcar (lambda (class)
                     (list class
                           (random-weight-vector (1+ hidden-size) generator)))
                   classes)))
    (loop repeat iterations
          do (dolist (example dataset)
               (let* ((input (augmented-features (example-features example)))
                      (hidden
                        (mapcar (lambda (weights)
                                  (tanh (dot-product weights input)))
                                input-weights))
                      (hidden-input (append hidden '(1d0)))
                      (probabilities
                        (softmax-alist
                         (mapcar (lambda (entry)
                                   (list (first entry)
                                         (dot-product (second entry)
                                                      hidden-input)))
                                 output-weights)))
                      (output-deltas
                        (mapcar
                         (lambda (class)
                           (list class
                                 (- (if (equal class
                                               (example-label example))
                                        1d0 0d0)
                                    (alist-value class probabilities))))
                         classes))
                      (hidden-deltas
                        (loop for hidden-value in hidden
                              for hidden-index from 0
                              collect
                              (* (- 1d0 (* hidden-value hidden-value))
                                 (loop for output in output-weights
                                       sum (* (nth hidden-index
                                                   (second output))
                                              (alist-value
                                               (first output)
                                               output-deltas)))))))
                 (dolist (output output-weights)
                   (let ((delta (alist-value (first output) output-deltas)))
                     (setf (second output)
                           (mapcar (lambda (weight value)
                                     (+ weight
                                        (* learning-rate delta value)))
                                   (second output) hidden-input))))
                 (setf input-weights
                       (mapcar
                        (lambda (weights delta)
                          (mapcar (lambda (weight value)
                                    (+ weight (* learning-rate delta value)))
                                  weights input))
                        input-weights hidden-deltas)))))
    (list :input-weights input-weights :output-weights output-weights)))

(defun neural-scores (parameters features)
  (let* ((input (augmented-features features))
         (hidden
           (mapcar (lambda (weights) (tanh (dot-product weights input)))
                   (getf parameters :input-weights)))
         (hidden-input (append hidden '(1d0))))
    (mapcar (lambda (entry)
              (list (first entry)
                    (dot-product (second entry) hidden-input)))
            (getf parameters :output-weights))))

(defun fit-classifier
    (algorithm dataset &key (seed 2402313) (iterations 200)
                       (learning-rate 0.03d0) (max-depth 5)
                       (tree-count 9) (hidden-size 6)
                       &allow-other-keys)
  "Fit one of the seven educational classifier families."
  (multiple-value-bind (feature-count classes)
      (training-shape dataset)
    (unless (> (length classes) 1)
      (error "Classifier training requires at least two classes."))
    (let ((parameters
            (case algorithm
              (:logistic-regression
               (fit-softmax-regression dataset classes feature-count
                                       iterations learning-rate))
              (:naive-bayes
               (fit-naive-bayes dataset classes feature-count))
              (:decision-tree
               (build-decision-tree
                dataset classes (loop for index below feature-count collect index)
                0 max-depth 2))
              (:random-forest
               (fit-random-forest dataset classes feature-count
                                  seed tree-count max-depth))
              (:linear-svm
               (fit-linear-svm dataset classes feature-count
                               iterations learning-rate))
              (:gradient-boosting
               (fit-boosted-stumps dataset classes feature-count
                                   (min 25 (max 1 iterations))))
              (:neural-network
               (fit-neural-network dataset classes feature-count seed
                                   iterations learning-rate hidden-size))
              (otherwise
               (error "Unsupported classifier algorithm ~S." algorithm)))))
      (list :model-version 1
            :algorithm algorithm
            :classes classes
            :feature-count feature-count
            :parameters parameters))))

(defun validate-prediction-features (model features)
  (unless (and (listp features)
               (= (getf model :feature-count) (length features))
               (every #'realp features))
    (error "Prediction features do not match the trained model."))
  features)

(defun predict-scores (model features)
  "Return a class-score association list for one feature vector."
  (validate-prediction-features model features)
  (case (getf model :algorithm)
    ((:logistic-regression :linear-svm)
     (linear-score-alist (getf model :parameters) features))
    (:naive-bayes
     (naive-bayes-scores (getf model :parameters) features))
    (:decision-tree
     (getf (tree-leaf (getf model :parameters) features) :distribution))
    (:random-forest
     (average-distributions
      (mapcar (lambda (tree)
                (getf (tree-leaf tree features) :distribution))
              (getf model :parameters))
      (getf model :classes)))
    (:gradient-boosting
     (boosted-scores (getf model :parameters) features))
    (:neural-network
     (neural-scores (getf model :parameters) features))
    (otherwise (error "Unsupported model algorithm."))))

(defun predict-probabilities (model features)
  "Return normalized class probabilities for one feature vector."
  (let ((scores (predict-scores model features)))
    (if (member (getf model :algorithm) '(:decision-tree :random-forest))
        scores
        (softmax-alist scores))))

(defun predict-class (model features)
  "Return the highest-probability class for one feature vector."
  (maximum-alist-key (predict-probabilities model features)))
