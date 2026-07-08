(in-package #:calibration-classifiers)

(defun make-deterministic-generator (seed)
  "Return a small portable linear-congruential pseudo-random generator."
  (unless (integerp seed)
    (error "Seed must be an integer, received ~S." seed))
  (let ((state (mod seed 2147483648)))
    (lambda ()
      (setf state (mod (+ (* 1103515245 state) 12345) 2147483648))
      (/ state 2147483648d0))))

(defun weighted-sum (features weights bias)
  (+ bias (reduce #'+ (mapcar #'* features weights) :initial-value 0d0)))

(defun generate-from-specification (count seed feature-generator weights bias
                                    score-scale score-bias)
  (unless (and (integerp count) (> count 1))
    (error "Dataset count must be an integer greater than one."))
  (let ((next-random (make-deterministic-generator seed)))
    (loop repeat count
          for features = (funcall feature-generator next-random)
          for latent = (weighted-sum features weights bias)
          for true-probability = (sigmoid latent)
          for label = (if (< (funcall next-random) true-probability) 1 0)
          ;; Scaling the latent score deliberately introduces realistic
          ;; overconfidence for the post-hoc calibrators to correct.
          for score = (+ (* score-scale latent) score-bias)
          for probability = (sigmoid score)
          collect (make-example features label score probability))))

(defun generate-loan-dataset (&key (count 240) (seed 2402313))
  "Generate synthetic Kenyan SACCO-style borrower examples."
  (generate-from-specification
   count seed
   (lambda (next)
     ;; income, repayment risk, mobile-money risk, debt ratio, rural-distance
     (list (funcall next) (funcall next) (funcall next)
           (funcall next) (funcall next)))
   '(-1.1d0 1.5d0 0.6d0 1.4d0 0.35d0)
   -0.9d0 1.7d0 0.2d0))

(defun generate-triage-dataset (&key (count 240) (seed 2402281))
  "Generate synthetic Kenyan county-hospital triage examples."
  (generate-from-specification
   count seed
   (lambda (next)
     ;; age risk, oxygen risk, pulse risk, symptom severity, comorbidity
     (list (funcall next) (funcall next) (funcall next)
           (funcall next) (funcall next)))
   '(0.45d0 2.0d0 1.25d0 1.1d0 0.8d0)
   -2.45d0 1.55d0 -0.15d0))

(defun generate-fraud-dataset (&key (count 240) (seed 2203750))
  "Generate synthetic Kenyan mobile-money transaction examples."
  (generate-from-specification
   count seed
   (lambda (next)
     ;; amount risk, night-time risk, sender risk, receiver risk, velocity
     (list (funcall next) (funcall next) (funcall next)
           (funcall next) (funcall next)))
   '(0.75d0 1.1d0 1.35d0 1.05d0 1.2d0)
   -2.75d0 1.8d0 0.1d0))

(defun make-scenario-dataset (scenario &key (count 240) (seed nil seed-supplied-p))
  "Generate a named :LOAN, :TRIAGE, or :FRAUD dataset."
  (case scenario
    (:loan (generate-loan-dataset
            :count count :seed (if seed-supplied-p seed 2402313)))
    (:triage (generate-triage-dataset
              :count count :seed (if seed-supplied-p seed 2402281)))
    (:fraud (generate-fraud-dataset
             :count count :seed (if seed-supplied-p seed 2203750)))
    (otherwise (error "Unknown scenario ~S; expected :LOAN, :TRIAGE, or :FRAUD."
                      scenario))))

(defun deterministic-shuffle (items generator)
  "Return a reproducibly shuffled copy of ITEMS."
  (let ((vector (coerce items 'vector)))
    (loop for index downfrom (1- (length vector)) above 0
          for swap-index = (floor (* (funcall generator) (1+ index)))
          do (rotatef (aref vector index) (aref vector swap-index)))
    (coerce vector 'list)))

(defun validate-split-ratios (ratios)
  (unless (and (listp ratios) (= 3 (length ratios))
               (every (lambda (ratio) (and (realp ratio) (> ratio 0)))
                      ratios)
               (< (abs (- 1d0 (reduce #'+ ratios))) 1d-9))
    (error "RATIOS must contain three positive values summing to one."))
  ratios)

(defun stratified-split-dataset
    (dataset &key (ratios '(0.6d0 0.2d0 0.2d0)) (seed 2402313))
  "Return deterministic stratified training, calibration, and evaluation sets."
  (unless (and (listp dataset) (>= (length dataset) 5))
    (error "A stratified split requires at least five examples."))
  (mapc #'validate-example dataset)
  (validate-split-ratios ratios)
  (let ((generator (make-deterministic-generator seed))
        (indexed (loop for example in dataset
                       for index from 0
                       collect (list index example)))
        (classes (remove-duplicates (mapcar #'example-label dataset)
                                    :test #'equal))
        (training nil)
        (calibration nil)
        (evaluation nil))
    (dolist (class classes)
      (let* ((members
               (deterministic-shuffle
                (remove class indexed
                        :key (lambda (pair)
                               (example-label (second pair)))
                        :test-not #'equal)
                generator))
             (count (length members))
             (training-count (floor (* count (first ratios))))
             (calibration-count (floor (* count (second ratios)))))
        (setf training
              (nconc training (subseq members 0 training-count)))
        (setf calibration
              (nconc calibration
                     (subseq members training-count
                             (+ training-count calibration-count))))
        (setf evaluation
              (nconc evaluation
                     (subseq members (+ training-count calibration-count))))))
    (setf training (deterministic-shuffle training generator)
          calibration (deterministic-shuffle calibration generator)
          evaluation (deterministic-shuffle evaluation generator))
    (values (mapcar #'second training)
            (mapcar #'second calibration)
            (mapcar #'second evaluation)
            (list :training (mapcar #'first training)
                  :calibration (mapcar #'first calibration)
                  :evaluation (mapcar #'first evaluation)))))
