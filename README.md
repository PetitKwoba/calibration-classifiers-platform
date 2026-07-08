# Common Lisp Classifier Calibration Platform

A classroom-focused calibration laboratory with a Common Lisp analytics/API
service and a React/TypeScript dashboard. It trains educational classifiers,
measures probability reliability, applies post-hoc calibration, and compares
baseline and calibrated predictions without leaking evaluation data.

All included datasets are synthetic. The project contains no real borrower,
patient, or mobile-money records.

## Capabilities

- Kenyan-style loan, hospital-triage, and mobile-money fraud scenarios
- CSV upload with label and feature-column mapping
- Deterministic stratified training/calibration/evaluation splits
- Binary and arbitrary multiclass labels
- Accuracy, ROC AUC, ECE, MCE, Brier Score, and log-loss
- Reliability diagrams, confidence histograms, and confusion matrices
- Platt, isotonic, temperature, and histogram-binning calibration
- Logistic regression, Gaussian Naive Bayes, CART, random forest, linear SVM,
  gradient boosting, and a one-hidden-layer neural network
- Persistent asynchronous experiments and safe JSON model storage
- CSV/JSON reports, configurable CLI, REST API, and accessible web dashboard

The algorithms are intentionally small list-processing implementations for
teaching. They are not optimized replacements for production ML libraries.

## Architecture

```text
Browser
   |
   v
Nginx + React dashboard (:8088)
   |
   v
Common Lisp /api/v1 service (:8080)
   |
   +-- single experiment worker
   +-- JSON/CSV persistent volume
   +-- calibration-classifiers ASDF system
```

The four-field example representation remains:

```lisp
(features label score probability)
```

For binary callers, `score` and `probability` are numbers. For multiclass
callers they are association lists such as:

```lisp
((:mild 0.6d0) (:critical 0.4d0))
```

## Run with Docker Compose

Prerequisites: Docker Desktop with the Linux engine running.

```powershell
docker compose up --build
```

Open <http://127.0.0.1:8088>. Experiment data and models persist in the
`calibration-data` named volume.

Health checks:

```powershell
curl.exe http://127.0.0.1:8088/healthz
curl.exe http://127.0.0.1:8088/api/v1/health
docker compose ps
```

Stop without deleting persisted work:

```powershell
docker compose down
```

## Local development

### Common Lisp

Requirements:

- SBCL
- Quicklisp
- Hunchentoot, Easy Routes, Yason, CL-CSV, and Bordeaux Threads
- OpenSSL libraries available to CL+SSL

Run the original dependency-free demonstration:

```powershell
sbcl --script scripts/run-demo.lisp
```

Run the API after setting the Quicklisp location:

```powershell
$env:QUICKLISP_SETUP = "C:\quicklisp\setup.lisp"
$env:CALIBRATION_STORAGE = ".data\"
sbcl --script scripts/run-server.lisp
```

### Dashboard

```powershell
cd frontend
npm install
npm run start
npm run dev
```

`npm run start` and `npm run dev` both launch the Vite UI on port `5173` and
proxy `/api` to port `8080`.

## Configurable CLI

With no arguments, `run-demo.lisp` retains the original three-scenario report.
Supplying arguments runs one classifier experiment:

```powershell
sbcl --script scripts/run-demo.lisp `
  --scenario fraud `
  --classifier random-forest `
  --calibrator temperature `
  --bins 12 `
  --ratios 0.6,0.2,0.2 `
  --seed 99 `
  --count 300 `
  --iterations 100 `
  --output reports/ `
  --format json
```

CSV input additionally requires mapping options:

```powershell
sbcl --script scripts/run-demo.lisp `
  --input data.csv `
  --label-column outcome `
  --feature-columns income,debt,history `
  --classifier logistic-regression `
  --calibrator platt `
  --output reports/ `
  --format csv
```

Supported options:

| Option | Default |
|---|---|
| `--scenario` | `loan` |
| `--input` | synthetic scenario |
| `--label-column` | required with `--input` |
| `--feature-columns` | required with `--input` |
| `--classifier` | `logistic-regression` |
| `--calibrator` | `platt` |
| `--bins` | `10` |
| `--ratios` | `0.6,0.2,0.2` |
| `--seed` | `2402313` |
| `--count` | `240` |
| `--iterations` | `200` |
| `--output` | `output/` |
| `--format` | `csv` |

## CSV contract

- UTF-8 comma-separated text with one header row
- Maximum 10 MB and 10,000 data rows
- Equal column counts on every row
- At least one numeric feature column
- At least two represented label classes
- Optional numeric raw-score or probability columns

Quoted fields and doubled quote characters are supported by the API upload
parser. Validation errors identify the affected row or mapping field.

## REST API

All JSON successes use `{"data": ...}`. Errors use:

```json
{
  "error": {
    "code": "validation_error",
    "message": "Readable explanation",
    "details": [
      {
        "field": "mapping",
        "message": "Column risk was not found.",
        "code": "invalid"
      }
    ]
  }
}
```

Endpoints:

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/v1/health` | Service health |
| GET | `/api/v1/capabilities` | Supported methods and limits |
| GET/POST | `/api/v1/datasets` | List or upload CSV datasets |
| GET | `/api/v1/datasets/:id/preview` | Header and first five rows |
| PATCH | `/api/v1/datasets/:id/mapping` | Validate column mapping |
| GET/POST | `/api/v1/experiments` | List or queue experiments |
| GET | `/api/v1/experiments/:id` | Poll experiment state |
| GET | `/api/v1/experiments/:id/reports?format=csv\|json` | Download results |
| GET | `/api/v1/models` | List persisted models |
| GET/DELETE | `/api/v1/models/:id` | Inspect or delete metadata/model |
| GET | `/api/v1/models/:id/download` | Download validated model JSON |

Example synthetic experiment:

```powershell
curl.exe -X POST http://127.0.0.1:8088/api/v1/experiments `
  -H "Content-Type: application/json" `
  -d '{"scenario":"loan","classifier":"logistic_regression","calibrator":"platt","bins":10,"seed":42}'
```

## Reproducibility and safety

- Classifier training uses only the training split.
- Calibrators use only the calibration split.
- Metrics use only the evaluation split.
- Exact split indices, ratios, seed, methods, metrics, chart points, confusion
  matrix, and calibration parameters are persisted with every result.
- Model files use a strict JSON parser. Uploaded content is never passed to the
  Common Lisp reader.
- Equal seeds and settings produce equal datasets, splits, and model behavior.

Small held-out datasets may show worse metrics after calibration. The platform
reports those outcomes rather than substituting training-set performance.

## Tests

Common Lisp analytics and CLI:

```powershell
sbcl --script tests/run-tests.lisp
```

Persistent service:

```powershell
sbcl --script tests/api-tests.lisp
```

HTTP contracts require Quicklisp dependencies:

```powershell
sbcl --load C:\quicklisp\setup.lisp --script tests/http-tests.lisp
```

Dashboard:

```powershell
cd frontend
npm install
npm run start
npm run test
npm run test:coverage
npm run build
npm run test:e2e
```

Use `npm run dev` for the same Vite server during active development.

The Vitest suite covers the dashboard, upload flow, charts, model library,
and accessibility checks. Playwright covers the same flows in a browser,
plus mobile layout and keyboard navigation.

