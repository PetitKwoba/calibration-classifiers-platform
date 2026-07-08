import fs from "node:fs";
import path from "node:path";

const root = process.cwd();
const docsDir = path.join(root, "docs");
const screenshotDir = path.join(docsDir, "screenshots");
const outDocx = path.join(docsDir, "Calibration_Platform_School_Documentation.docx");
const buildDir = path.join(root, "output", "docx-build");

fs.rmSync(buildDir, { recursive: true, force: true });
fs.mkdirSync(path.join(buildDir, "_rels"), { recursive: true });
fs.mkdirSync(path.join(buildDir, "docProps"), { recursive: true });
fs.mkdirSync(path.join(buildDir, "word", "_rels"), { recursive: true });
fs.mkdirSync(path.join(buildDir, "word", "media"), { recursive: true });
fs.mkdirSync(docsDir, { recursive: true });

const screenshots = [
  ["01-dashboard.png", "Figure 1: Experiment dashboard showing recent classifier calibration runs."],
  ["02-new-experiment-wizard.png", "Figure 2: New experiment wizard for selecting dataset, classifier, calibration method, and split settings."],
  ["03-capabilities-or-settings.png", "Figure 3: Frontend controls populated from backend API capabilities."],
  ["04-experiment-results-metrics.png", "Figure 4: Baseline and calibrated metric comparison after an experiment completes."],
  ["05-reliability-diagram.png", "Figure 5: Reliability diagram comparing predicted confidence with observed accuracy."],
  ["06-confidence-histogram.png", "Figure 6: Confidence histogram showing the distribution of prediction confidence values."],
  ["07-confusion-matrix.png", "Figure 7: Confusion matrix showing actual versus predicted classes."],
  ["08-model-library.png", "Figure 8: Model library showing persisted trained models available for download or deletion."],
  ["09-csv-upload-mapping.png", "Figure 9: CSV upload and column-mapping workflow for custom datasets."],
  ["10-api-health.png", "Figure 10: Backend health endpoint confirming the Common Lisp API is running."],
  ["11-test-results.png", "Figure 11: Test output showing successful HTTP contract tests."],
  ["12-docker-compose.png", "Figure 12: Docker Compose service status placeholder for frontend, backend, and persistence volume."],
];

for (const [file] of screenshots) {
  const source = path.join(screenshotDir, file);
  if (fs.existsSync(source)) {
    fs.copyFileSync(source, path.join(buildDir, "word", "media", file));
  }
}

function esc(value) {
  return String(value)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

function pngSize(file) {
  const buffer = fs.readFileSync(file);
  return { width: buffer.readUInt32BE(16), height: buffer.readUInt32BE(20) };
}

function p(text = "", style = "Normal") {
  const styleXml = style === "Normal" ? "" : `<w:pPr><w:pStyle w:val="${style}"/></w:pPr>`;
  return `<w:p>${styleXml}<w:r><w:t xml:space="preserve">${esc(text)}</w:t></w:r></w:p>`;
}

function pRuns(runs, style = "Normal") {
  const styleXml = style === "Normal" ? "" : `<w:pPr><w:pStyle w:val="${style}"/></w:pPr>`;
  return `<w:p>${styleXml}${runs.map((run) => {
    const props = [
      run.bold ? "<w:b/>" : "",
      run.italic ? "<w:i/>" : "",
      run.code ? '<w:rFonts w:ascii="Consolas" w:hAnsi="Consolas"/>' : "",
    ].join("");
    return `<w:r>${props ? `<w:rPr>${props}</w:rPr>` : ""}<w:t xml:space="preserve">${esc(run.text)}</w:t></w:r>`;
  }).join("")}</w:p>`;
}

function heading(text, level = 1) {
  return p(text, `Heading${level}`);
}

function bullet(items) {
  return items.map((item) =>
    `<w:p><w:pPr><w:pStyle w:val="Bullet"/></w:pPr><w:r><w:t>${esc(item)}</w:t></w:r></w:p>`
  ).join("");
}

function codeBlock(text) {
  return `<w:p><w:pPr><w:pStyle w:val="Code"/></w:pPr><w:r><w:t xml:space="preserve">${esc(text)}</w:t></w:r></w:p>`;
}

function table(rows, widths = []) {
  const total = widths.reduce((sum, value) => sum + value, 0) || 9360;
  const grid = widths.length
    ? `<w:tblGrid>${widths.map((width) => `<w:gridCol w:w="${width}"/>`).join("")}</w:tblGrid>`
    : "";
  const body = rows.map((row, rowIndex) =>
    `<w:tr>${row.map((cell, index) => {
      const width = widths[index] || Math.floor(total / row.length);
      const fill = rowIndex === 0 ? '<w:shd w:fill="F2F4F7"/>' : "";
      const bold = rowIndex === 0 ? "<w:b/>" : "";
      return `<w:tc><w:tcPr><w:tcW w:w="${width}" w:type="dxa"/>${fill}</w:tcPr><w:p><w:r><w:rPr>${bold}</w:rPr><w:t xml:space="preserve">${esc(cell)}</w:t></w:r></w:p></w:tc>`;
    }).join("")}</w:tr>`
  ).join("");
  return `<w:tbl><w:tblPr><w:tblW w:w="9360" w:type="dxa"/><w:tblBorders><w:top w:val="single" w:sz="4" w:color="D9E2EC"/><w:left w:val="single" w:sz="4" w:color="D9E2EC"/><w:bottom w:val="single" w:sz="4" w:color="D9E2EC"/><w:right w:val="single" w:sz="4" w:color="D9E2EC"/><w:insideH w:val="single" w:sz="4" w:color="D9E2EC"/><w:insideV w:val="single" w:sz="4" w:color="D9E2EC"/></w:tblBorders><w:tblCellMar><w:top w:w="80" w:type="dxa"/><w:left w:w="120" w:type="dxa"/><w:bottom w:w="80" w:type="dxa"/><w:right w:w="120" w:type="dxa"/></w:tblCellMar></w:tblPr>${grid}${body}</w:tbl>${p("")}`;
}

function pageBreak() {
  return '<w:p><w:r><w:br w:type="page"/></w:r></w:p>';
}

function image(fileName, caption, relId, maxInches = 6.1) {
  const source = path.join(screenshotDir, fileName);
  if (!fs.existsSync(source)) {
    return p(`[Insert Screenshot: docs/screenshots/${fileName}]`, "Caption") + p(caption, "Caption");
  }
  const { width, height } = pngSize(source);
  const displayWidth = maxInches;
  const displayHeight = displayWidth * (height / width);
  const cx = Math.round(displayWidth * 914400);
  const cy = Math.round(displayHeight * 914400);
  return `<w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0"><wp:extent cx="${cx}" cy="${cy}"/><wp:docPr id="${relId.replace("rId", "")}" name="${esc(fileName)}"/><a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:nvPicPr><pic:cNvPr id="0" name="${esc(fileName)}"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="${relId}"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="${cx}" cy="${cy}"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>${p(caption, "Caption")}`;
}

const rels = screenshots
  .filter(([file]) => fs.existsSync(path.join(screenshotDir, file)))
  .map(([file], index) => [file, `rId${index + 1}`]);
const relMap = new Map(rels);

const content = [];

content.push(p("Common Lisp Classifier Calibration Platform", "Title"));
content.push(p("A Full-Stack Classifier Calibration Toolkit", "Subtitle"));
content.push(p(""));
content.push(table([
  ["Field", "Details"],
  ["Student Name", "[Student Name]"],
  ["Registration Number", "[Registration Number]"],
  ["Course/Unit", "[Course Name]"],
  ["Institution", "[Institution Name]"],
  ["Lecturer", "[Lecturer Name]"],
  ["Submission Date", "[Submission Date]"],
], [2600, 6760]));
content.push(p("This report documents the design, implementation, verification, and usage of a classroom-focused classifier calibration platform built with Common Lisp and React.", "Callout"));
content.push(pageBreak());

content.push(heading("Table of Contents", 1));
[
  "Abstract", "Introduction", "Problem Statement", "Objectives", "Scope of the Project",
  "Technologies Used", "System Architecture", "Data Representation", "Dataset Scenarios",
  "Classifiers Implemented", "Calibration Methods", "Evaluation Metrics", "Backend Implementation",
  "Frontend Implementation", "API Documentation", "User Guide", "Testing and Verification",
  "Development Challenges and Solutions", "Limitations", "Future Improvements", "Conclusion",
  "References", "Appendix", "Screenshot Placement Guide"
].forEach((item, index) => content.push(p(`${index + 1}. ${item}`)));
content.push(pageBreak());

content.push(heading("Abstract", 1));
content.push(p("This project implements a full-stack classifier calibration platform for classroom and academic use. The system trains educational classifiers, evaluates how reliable their probability estimates are, and applies post-hoc calibration methods to improve the relationship between predicted confidence and observed outcomes. The backend is implemented in Common Lisp using SBCL and ASDF, while the user interface is implemented using React and TypeScript. The platform supports deterministic synthetic datasets for loan risk, hospital triage, and mobile-money fraud scenarios, and it also allows CSV upload with column mapping for custom datasets. It reports metrics such as accuracy, AUC, Expected Calibration Error, Maximum Calibration Error, Brier Score, and log-loss. Results are displayed through metric cards, reliability diagrams, confidence histograms, confusion matrices, downloadable reports, and saved model artifacts. The final system demonstrates how classifier confidence can be audited, calibrated, and communicated through a clear analytics workflow."));

content.push(heading("Introduction", 1));
content.push(p("Classifier calibration is the process of checking whether predicted probabilities match real-world outcome frequencies. For example, if a model predicts many cases with 80 percent confidence, about 80 percent of those cases should be correct for the model to be well calibrated. A classifier may have good accuracy while still producing misleading probabilities, which is risky in decision-support environments."));
content.push(p("This project demonstrates classifier calibration using local, synthetic, classroom-safe scenarios. Loan approval, hospital triage, and mobile-money fraud are used because they represent practical decisions where confidence matters. The academic purpose is to show how raw model scores can be converted into better probability estimates and how calibration quality can be measured and visualized."));

content.push(heading("Problem Statement", 1));
content.push(p("Many machine-learning classifiers output scores or probabilities that do not match observed outcomes. A model may be overconfident, underconfident, or inconsistent across probability ranges. This project addresses the problem by building a toolkit that trains classifiers, separates training/calibration/evaluation data, applies calibration methods, and compares baseline and calibrated predictions using formal metrics and visual reports."));

content.push(heading("Objectives", 1));
content.push(heading("General Objective", 2));
content.push(p("To build a full-stack classifier calibration platform that demonstrates how classifier probability estimates can be evaluated, calibrated, visualized, and reported."));
content.push(heading("Specific Objectives", 2));
content.push(bullet([
  "Generate deterministic synthetic datasets for loan, triage, and fraud scenarios.",
  "Train multiple educational classifiers using Common Lisp implementations.",
  "Apply Platt scaling, isotonic regression, temperature scaling, and histogram-binning calibration.",
  "Compute accuracy, AUC, ECE, MCE, Brier Score, log-loss, reliability points, histograms, and confusion matrices.",
  "Provide access through a command-line interface, REST API, and React dashboard.",
  "Persist experiment results, reports, split indices, and validated model artifacts.",
]));

content.push(heading("Scope of the Project", 1));
content.push(table([
  ["In Scope", "Out of Scope"],
  ["Local classroom use and single-user experimentation.", "Authentication, role management, and public internet hardening."],
  ["Synthetic datasets and CSV upload.", "Use of real borrower, patient, or mobile-money records."],
  ["Educational classifiers and calibration methods.", "Production-grade optimized machine-learning libraries."],
  ["CSV/JSON reports, charts, and persisted models.", "Cloud-hosted enterprise deployment."],
], [4680, 4680]));

content.push(heading("Technologies Used", 1));
content.push(table([
  ["Technology", "Purpose"],
  ["Common Lisp / SBCL", "Analytics engine, classifier implementations, API, persistence, and CLI."],
  ["ASDF", "Common Lisp project definition and loading."],
  ["Hunchentoot / Easy Routes", "HTTP server and REST route handling."],
  ["Yason", "JSON encoding and decoding."],
  ["React + TypeScript", "Interactive dashboard user interface."],
  ["Vite", "Frontend development server and build system."],
  ["Recharts", "Reliability diagrams and histogram charts."],
  ["Docker Compose", "Container orchestration for backend, frontend, and persistent volume."],
  ["Vitest / Playwright / Lisp tests", "Automated verification across frontend, backend, and browser workflows."],
], [2700, 6660]));

content.push(heading("System Architecture", 1));
content.push(p("The platform uses a browser-based dashboard connected to a Common Lisp API. The dashboard sends requests to versioned endpoints under /api/v1. The Lisp service validates inputs, queues experiments, runs classifier training and calibration through a local worker, then persists results and models as JSON/CSV files. The frontend polls experiment status and visualizes completed metrics."));
content.push(codeBlock("Browser Dashboard\n   |\n   v\nReact / Vite Frontend\n   |\n   v\nCommon Lisp REST API (/api/v1)\n   |\n   +-- Experiment Worker\n   +-- Classifier + Calibration Engine\n   +-- JSON/CSV Persistence\n   +-- Report and Model Downloads"));
content.push(image("03-capabilities-or-settings.png", screenshots[2][1], relMap.get("03-capabilities-or-settings.png")));

content.push(heading("Data Representation", 1));
content.push(p("The core example representation is a four-field list:"));
content.push(codeBlock("(features label score probability)"));
content.push(table([
  ["Field", "Meaning"],
  ["features", "A list of numeric values used by the classifier."],
  ["label", "The true class or outcome."],
  ["score", "The raw classifier score before calibration."],
  ["probability", "The predicted probability or class-probability association list."],
], [2400, 6960]));
content.push(p("For binary classifiers, score and probability are numeric values. For multiclass classifiers, they are represented as association lists such as ((:mild 0.6d0) (:critical 0.4d0))."));

content.push(heading("Dataset Scenarios", 1));
content.push(table([
  ["Scenario", "Description"],
  ["Loan approval/risk", "A Kenyan-style synthetic lending scenario using features such as income, repayment history, mobile-money activity, debt ratio, and distance."],
  ["Hospital triage", "A synthetic health-priority scenario intended for classification and calibration demonstration."],
  ["Mobile-money fraud", "A synthetic financial-transaction scenario for identifying suspicious activity."],
  ["CSV upload", "A user-provided dataset with feature and label columns mapped through the dashboard."],
], [2400, 6960]));

content.push(heading("Classifiers Implemented", 1));
content.push(bullet([
  "Logistic regression for linear probabilistic classification.",
  "Gaussian Naive Bayes for feature-likelihood based classification.",
  "CART decision tree using Gini impurity.",
  "Random forest using bootstrap samples and feature subsampling.",
  "One-vs-rest linear SVM using hinge-loss gradient descent.",
  "One-vs-rest gradient boosting with decision stumps.",
  "One-hidden-layer neural network using softmax and backpropagation.",
]));

content.push(heading("Calibration Methods", 1));
content.push(table([
  ["Method", "Purpose"],
  ["No calibration", "Baseline model probabilities are evaluated without adjustment."],
  ["Platt scaling", "Fits a logistic transformation over raw scores."],
  ["Isotonic regression", "Learns a monotonic piecewise mapping from score to probability."],
  ["Temperature scaling", "Optimizes a positive temperature parameter for probability smoothing."],
  ["Histogram binning", "Groups predictions into equal-width or equal-frequency bins and assigns empirical probabilities."],
], [2600, 6760]));
content.push(image("05-reliability-diagram.png", screenshots[4][1], relMap.get("05-reliability-diagram.png")));

content.push(heading("Evaluation Metrics", 1));
content.push(table([
  ["Metric", "Meaning"],
  ["Accuracy", "Fraction of predictions with the correct class."],
  ["ROC AUC", "Ranking quality of positive examples above negative examples; multiclass uses one-vs-rest evaluation."],
  ["Expected Calibration Error", "Weighted average difference between confidence and observed accuracy across bins."],
  ["Maximum Calibration Error", "Largest calibration gap among probability bins."],
  ["Brier Score", "Mean squared error between predicted probabilities and outcomes."],
  ["Log-loss", "Penalizes confident incorrect predictions."],
  ["Confusion matrix", "Counts actual versus predicted class outcomes."],
  ["Reliability diagram", "Plots confidence against observed accuracy."],
  ["Confidence histogram", "Shows the distribution of prediction confidence values."],
], [2600, 6760]));
content.push(image("04-experiment-results-metrics.png", screenshots[3][1], relMap.get("04-experiment-results-metrics.png")));
content.push(image("06-confidence-histogram.png", screenshots[5][1], relMap.get("06-confidence-histogram.png")));
content.push(image("07-confusion-matrix.png", screenshots[6][1], relMap.get("07-confusion-matrix.png")));

content.push(heading("Backend Implementation", 1));
content.push(p("The backend is implemented as ASDF systems. The dependency-free analytics system contains dataset generation, scoring, calibration, metrics, reporting, persistence, classifier implementations, and CLI support. The platform system adds persistent dataset/model/experiment services, while the HTTP system exposes the REST API."));
content.push(bullet([
  "ASDF systems organize the analytics core and HTTP platform.",
  "A local worker queue prevents long experiments from blocking HTTP requests.",
  "Experiment records include configuration, split indices, metrics, chart points, confusion matrix, calibration parameters, and seed.",
  "Model save/load uses a safe JSON parser; uploaded model content is never passed to the Common Lisp reader.",
]));

content.push(heading("Frontend Implementation", 1));
content.push(p("The frontend is a Vite React/TypeScript dashboard. It provides a compact analytics workspace for configuring experiments, uploading CSV files, polling status, inspecting results, and downloading reports or models."));
content.push(bullet([
  "Experiment dashboard shows recent runs and statuses.",
  "New experiment wizard supports synthetic scenarios and CSV upload.",
  "Result pages show metric comparisons, reliability diagrams, histograms, and confusion matrices.",
  "Model library lists persisted models with download and delete actions.",
  "The UI uses accessible labels, keyboard-operable controls, visible focus styles, and responsive layouts.",
]));
content.push(image("01-dashboard.png", screenshots[0][1], relMap.get("01-dashboard.png")));
content.push(image("08-model-library.png", screenshots[7][1], relMap.get("08-model-library.png")));

content.push(heading("API Documentation", 1));
content.push(table([
  ["Method", "Endpoint", "Purpose"],
  ["GET", "/api/v1/health", "Service health check."],
  ["GET", "/api/v1/capabilities", "Supported classifiers, calibrators, scenarios, and upload limits."],
  ["POST", "/api/v1/datasets", "Upload a CSV dataset."],
  ["PATCH", "/api/v1/datasets/:id/mapping", "Validate and save CSV label/feature mapping."],
  ["GET", "/api/v1/datasets/:id/preview", "Return columns and first rows."],
  ["POST", "/api/v1/experiments", "Queue a new experiment."],
  ["GET", "/api/v1/experiments/:id", "Poll experiment status and result."],
  ["GET", "/api/v1/experiments/:id/reports?format=csv|json", "Download reports."],
  ["GET", "/api/v1/models", "List saved models."],
  ["GET", "/api/v1/models/:id/download", "Download model JSON."],
  ["DELETE", "/api/v1/models/:id", "Delete a saved model."],
], [1300, 3500, 4560]));
content.push(image("10-api-health.png", screenshots[9][1], relMap.get("10-api-health.png")));

content.push(heading("User Guide", 1));
content.push(heading("Starting the Backend Locally", 2));
content.push(codeBlock("powershell.exe -ExecutionPolicy Bypass -File .\\scripts\\start-api-local.ps1"));
content.push(heading("Starting the Frontend Locally", 2));
content.push(codeBlock("powershell.exe -ExecutionPolicy Bypass -File .\\scripts\\start-frontend-local.ps1"));
content.push(heading("Opening the Dashboard", 2));
content.push(p("Open http://127.0.0.1:5173/ in a browser. The frontend proxies API requests to the Lisp backend on port 8080."));
content.push(heading("Running a Synthetic Experiment", 2));
content.push(bullet([
  "Open New experiment.",
  "Select Synthetic scenario.",
  "Choose scenario, classifier, calibrator, bins, seed, and iterations.",
  "Click Run experiment.",
  "Open the completed result to review metrics and charts.",
]));
content.push(image("02-new-experiment-wizard.png", screenshots[1][1], relMap.get("02-new-experiment-wizard.png")));
content.push(heading("Uploading a CSV Dataset", 2));
content.push(bullet([
  "Select Upload CSV in the wizard.",
  "Choose a CSV file with a header row.",
  "Map the label column and numeric feature columns.",
  "Run an experiment using the uploaded dataset.",
]));
content.push(image("09-csv-upload-mapping.png", screenshots[8][1], relMap.get("09-csv-upload-mapping.png")));

content.push(heading("Testing and Verification", 1));
content.push(table([
  ["Test Area", "Command or Method"],
  ["Lisp analytics tests", "sbcl --script tests/run-tests.lisp"],
  ["Persistent service tests", "sbcl --script tests/api-tests.lisp"],
  ["HTTP contract tests", "sbcl --load C:\\quicklisp\\setup.lisp --script tests/http-tests.lisp"],
  ["Frontend unit tests", "cd frontend; npm run test"],
  ["Frontend coverage", "cd frontend; npm run test:coverage"],
  ["Frontend build", "cd frontend; npm run build"],
  ["Browser smoke tests", "Playwright browser checks for dashboard and experiment pages."],
  ["Docker Compose", "docker compose up --build and docker compose ps."],
], [2800, 6560]));
content.push(image("11-test-results.png", screenshots[10][1], relMap.get("11-test-results.png")));

content.push(heading("Deployment", 1));
content.push(p("Docker Compose is the primary container runtime. It runs the Common Lisp API, the Nginx-hosted frontend, and a named persistence volume. On the local machine used during documentation, Docker Engine was not reachable, so Docker status should be captured when Docker Desktop Linux engine is running."));
content.push(codeBlock("docker compose up --build\ndocker compose ps\ncurl.exe http://127.0.0.1:8088/api/v1/health"));
content.push(image("12-docker-compose.png", screenshots[11][1], relMap.get("12-docker-compose.png")));

content.push(heading("Development Challenges and Solutions", 1));
content.push(table([
  ["Challenge", "Solution"],
  ["Frontend white screen on the experiment wizard.", "The backend encoded calibrators as a JSON object instead of an array. The JSON encoding guard was updated so keyword arrays remain arrays."],
  ["Windows SBCL startup complications.", "Local scripts were added to set SBCL_HOME, Quicklisp, cache paths, OpenSSL DLL path, storage, and port consistently."],
  ["PowerShell treated harmless ASDF stderr warnings as native command errors.", "The backend launcher routes SBCL output through cmd.exe redirection so warnings are logged without killing startup."],
  ["Docker Engine unavailable during local verification.", "Local SBCL + Vite startup was used, with Docker verification documented as a deployment check."],
], [3100, 6260]));

content.push(heading("Limitations", 1));
content.push(bullet([
  "The algorithms are educational implementations and are not optimized replacements for production ML libraries.",
  "The platform is designed for local/classroom use and datasets up to 10,000 rows.",
  "There is no authentication or multi-user permission model.",
  "The included datasets are synthetic and do not represent real people or institutions.",
  "Some classifier implementations are simplified to support teaching and readability.",
]));

content.push(heading("Future Improvements", 1));
content.push(bullet([
  "Add authentication and role-based access for shared lab environments.",
  "Provide more chart export options such as PNG and PDF downloads.",
  "Add more dataset templates and guided classroom exercises.",
  "Improve automated deployment and Docker smoke checks.",
  "Add more calibration methods and comparative model explanation views.",
  "Improve large-dataset performance through optimized numerical routines.",
]));

content.push(heading("Conclusion", 1));
content.push(p("The Common Lisp Classifier Calibration Platform successfully demonstrates how classifier confidence can be evaluated and improved through calibration. It combines a Common Lisp analytics engine, a REST API, a React dashboard, deterministic datasets, multiple classifiers, calibration methods, charts, downloadable reports, persisted models, and tests. The project is suitable for classroom demonstrations because it keeps the algorithms transparent while still providing a modern full-stack interface."));

content.push(heading("References", 1));
content.push(bullet([
  "ANSI Common Lisp and SBCL documentation.",
  "ASDF system definition documentation.",
  "React, TypeScript, Vite, and Recharts documentation.",
  "General machine-learning calibration concepts including Platt scaling, isotonic regression, Brier Score, log-loss, reliability diagrams, and calibration error metrics.",
]));

content.push(heading("Appendix", 1));
content.push(heading("Example CLI Command", 2));
content.push(codeBlock("sbcl --script scripts/run-demo.lisp --scenario fraud --classifier random-forest --calibrator temperature --bins 12 --seed 99 --count 300 --iterations 100 --output reports/ --format json"));
content.push(heading("Example CSV Schema", 2));
content.push(codeBlock("income,repayment,mobile,debt,distance,label\n45000,0.91,230,0.28,4,1\n18000,0.44,80,0.74,19,0"));
content.push(heading("Example API Request", 2));
content.push(codeBlock("curl.exe -X POST http://127.0.0.1:5173/api/v1/experiments -H \"Content-Type: application/json\" -d \"{\\\"scenario\\\":\\\"loan\\\",\\\"classifier\\\":\\\"logistic_regression\\\",\\\"calibrator\\\":\\\"platt\\\"}\""));

content.push(heading("Screenshot Placement Guide", 1));
content.push(table([
  ["Screenshot File", "Where to Place It", "Purpose"],
  ["01-dashboard.png", "Frontend Implementation", "Show dashboard and recent runs."],
  ["02-new-experiment-wizard.png", "User Guide", "Show synthetic experiment configuration."],
  ["03-capabilities-or-settings.png", "System Architecture / Frontend Implementation", "Show backend-provided options in controls."],
  ["04-experiment-results-metrics.png", "Evaluation Metrics", "Show before/after metrics."],
  ["05-reliability-diagram.png", "Calibration Methods", "Show calibration visualization."],
  ["06-confidence-histogram.png", "Evaluation Metrics", "Show confidence distribution."],
  ["07-confusion-matrix.png", "Evaluation Metrics", "Show actual vs predicted counts."],
  ["08-model-library.png", "Frontend Implementation", "Show persisted model management."],
  ["09-csv-upload-mapping.png", "User Guide", "Show upload and mapping workflow."],
  ["10-api-health.png", "API Documentation", "Show backend health response."],
  ["11-test-results.png", "Testing and Verification", "Show passing HTTP tests."],
  ["12-docker-compose.png", "Deployment", "Show Docker status when available."],
], [2300, 3300, 3760]));

const imageRels = rels.map(([file, id]) =>
  `<Relationship Id="${id}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/${esc(file)}"/>`
).join("");

const documentXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:wpc="http://schemas.microsoft.com/office/word/2010/wordprocessingCanvas"
  xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006"
  xmlns:o="urn:schemas-microsoft-com:office:office"
  xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"
  xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math"
  xmlns:v="urn:schemas-microsoft-com:vml"
  xmlns:wp14="http://schemas.microsoft.com/office/word/2010/wordprocessingDrawing"
  xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"
  xmlns:w10="urn:schemas-microsoft-com:office:word"
  xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
  xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml"
  xmlns:wpg="http://schemas.microsoft.com/office/word/2010/wordprocessingGroup"
  xmlns:wpi="http://schemas.microsoft.com/office/word/2010/wordprocessingInk"
  xmlns:wne="http://schemas.microsoft.com/office/word/2006/wordml"
  xmlns:wps="http://schemas.microsoft.com/office/word/2010/wordprocessingShape"
  mc:Ignorable="w14 wp14"><w:body>${content.join("")}<w:sectPr><w:pgSz w:w="12240" w:h="15840"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="708" w:footer="708" w:gutter="0"/></w:sectPr></w:body></w:document>`;

const stylesXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/><w:pPr><w:spacing w:after="120" w:line="264" w:lineRule="auto"/></w:pPr><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri"/><w:sz w:val="22"/><w:color w:val="000000"/></w:rPr></w:style>
  <w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:qFormat/><w:pPr><w:spacing w:after="160"/><w:jc w:val="center"/></w:pPr><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri"/><w:b/><w:sz w:val="40"/><w:color w:val="0B2545"/></w:rPr></w:style>
  <w:style w:type="paragraph" w:styleId="Subtitle"><w:name w:val="Subtitle"/><w:qFormat/><w:pPr><w:spacing w:after="240"/><w:jc w:val="center"/></w:pPr><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri"/><w:i/><w:sz w:val="26"/><w:color w:val="1F4D78"/></w:rPr></w:style>
  <w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="Heading 1"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="320" w:after="160"/></w:pPr><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri"/><w:b/><w:sz w:val="32"/><w:color w:val="2E74B5"/></w:rPr></w:style>
  <w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="Heading 2"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="240" w:after="120"/></w:pPr><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri"/><w:b/><w:sz w:val="26"/><w:color w:val="2E74B5"/></w:rPr></w:style>
  <w:style w:type="paragraph" w:styleId="Heading3"><w:name w:val="Heading 3"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="160" w:after="80"/></w:pPr><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri"/><w:b/><w:sz w:val="24"/><w:color w:val="1F4D78"/></w:rPr></w:style>
  <w:style w:type="paragraph" w:styleId="Bullet"><w:name w:val="Bullet"/><w:basedOn w:val="Normal"/><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr><w:ind w:left="720" w:hanging="360"/><w:spacing w:after="80"/></w:pPr><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri"/><w:sz w:val="22"/></w:rPr></w:style>
  <w:style w:type="paragraph" w:styleId="Caption"><w:name w:val="Caption"/><w:basedOn w:val="Normal"/><w:pPr><w:spacing w:before="80" w:after="160"/><w:jc w:val="center"/></w:pPr><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri"/><w:i/><w:sz w:val="20"/><w:color w:val="555555"/></w:rPr></w:style>
  <w:style w:type="paragraph" w:styleId="Code"><w:name w:val="Code"/><w:basedOn w:val="Normal"/><w:pPr><w:spacing w:before="80" w:after="120"/><w:ind w:left="360"/></w:pPr><w:rPr><w:rFonts w:ascii="Consolas" w:hAnsi="Consolas"/><w:sz w:val="19"/><w:color w:val="111827"/></w:rPr></w:style>
  <w:style w:type="paragraph" w:styleId="Callout"><w:name w:val="Callout"/><w:basedOn w:val="Normal"/><w:pPr><w:spacing w:before="160" w:after="160"/></w:pPr><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri"/><w:b/><w:color w:val="0B2545"/></w:rPr></w:style>
</w:styles>`;

const numberingXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:abstractNum w:abstractNumId="0">
    <w:multiLevelType w:val="hybridMultilevel"/>
    <w:lvl w:ilvl="0">
      <w:start w:val="1"/>
      <w:numFmt w:val="bullet"/>
      <w:lvlText w:val="•"/>
      <w:lvlJc w:val="left"/>
      <w:pPr><w:tabs><w:tab w:val="num" w:pos="720"/></w:tabs><w:ind w:left="720" w:hanging="360"/></w:pPr>
      <w:rPr><w:rFonts w:ascii="Symbol" w:hAnsi="Symbol" w:hint="default"/></w:rPr>
    </w:lvl>
  </w:abstractNum>
  <w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num>
</w:numbering>`;

fs.writeFileSync(path.join(buildDir, "[Content_Types].xml"), `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Default Extension="png" ContentType="image/png"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
  <Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/>
  <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>
  <Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>
</Types>`);

fs.writeFileSync(path.join(buildDir, "_rels", ".rels"), `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>
  <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/>
</Relationships>`);

fs.writeFileSync(path.join(buildDir, "word", "_rels", "document.xml.rels"), `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rStyles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  <Relationship Id="rNumbering" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering" Target="numbering.xml"/>
  ${imageRels}
</Relationships>`);

fs.writeFileSync(path.join(buildDir, "word", "document.xml"), documentXml);
fs.writeFileSync(path.join(buildDir, "word", "styles.xml"), stylesXml);
fs.writeFileSync(path.join(buildDir, "word", "numbering.xml"), numberingXml);
fs.writeFileSync(path.join(buildDir, "docProps", "core.xml"), `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:dcmitype="http://purl.org/dc/dcmitype/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <dc:title>Common Lisp Classifier Calibration Platform</dc:title>
  <dc:creator>Codex</dc:creator>
  <cp:lastModifiedBy>Codex</cp:lastModifiedBy>
  <dcterms:created xsi:type="dcterms:W3CDTF">${new Date().toISOString()}</dcterms:created>
  <dcterms:modified xsi:type="dcterms:W3CDTF">${new Date().toISOString()}</dcterms:modified>
</cp:coreProperties>`);
fs.writeFileSync(path.join(buildDir, "docProps", "app.xml"), `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties" xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes"><Application>Codex</Application></Properties>`);

function crc32(buffer) {
  let crc = 0xffffffff;
  for (const byte of buffer) {
    crc = (crc >>> 8) ^ crcTable[(crc ^ byte) & 0xff];
  }
  return (crc ^ 0xffffffff) >>> 0;
}

const crcTable = Array.from({ length: 256 }, (_, n) => {
  let c = n;
  for (let k = 0; k < 8; k += 1) {
    c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
  }
  return c >>> 0;
});

function dosDateTime(date = new Date()) {
  const year = Math.max(1980, date.getFullYear());
  const dosTime = (date.getHours() << 11) | (date.getMinutes() << 5) | Math.floor(date.getSeconds() / 2);
  const dosDate = ((year - 1980) << 9) | ((date.getMonth() + 1) << 5) | date.getDate();
  return { dosDate, dosTime };
}

function collectFiles(directory, prefix = "") {
  const entries = [];
  for (const name of fs.readdirSync(directory)) {
    const full = path.join(directory, name);
    const relative = prefix ? `${prefix}/${name}` : name;
    if (fs.statSync(full).isDirectory()) {
      entries.push(...collectFiles(full, relative));
    } else {
      entries.push([relative, full]);
    }
  }
  return entries;
}

function writeZip(sourceDir, zipPath) {
  const files = collectFiles(sourceDir)
    .sort(([a], [b]) => a === "[Content_Types].xml" ? -1 : b === "[Content_Types].xml" ? 1 : a.localeCompare(b));
  const localParts = [];
  const centralParts = [];
  let offset = 0;
  const { dosDate, dosTime } = dosDateTime();

  for (const [relative, full] of files) {
    const nameBuffer = Buffer.from(relative, "utf8");
    const data = fs.readFileSync(full);
    const crc = crc32(data);

    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(20, 4);
    local.writeUInt16LE(0x0800, 6);
    local.writeUInt16LE(0, 8);
    local.writeUInt16LE(dosTime, 10);
    local.writeUInt16LE(dosDate, 12);
    local.writeUInt32LE(crc, 14);
    local.writeUInt32LE(data.length, 18);
    local.writeUInt32LE(data.length, 22);
    local.writeUInt16LE(nameBuffer.length, 26);
    local.writeUInt16LE(0, 28);
    localParts.push(local, nameBuffer, data);

    const central = Buffer.alloc(46);
    central.writeUInt32LE(0x02014b50, 0);
    central.writeUInt16LE(20, 4);
    central.writeUInt16LE(20, 6);
    central.writeUInt16LE(0x0800, 8);
    central.writeUInt16LE(0, 10);
    central.writeUInt16LE(dosTime, 12);
    central.writeUInt16LE(dosDate, 14);
    central.writeUInt32LE(crc, 16);
    central.writeUInt32LE(data.length, 20);
    central.writeUInt32LE(data.length, 24);
    central.writeUInt16LE(nameBuffer.length, 28);
    central.writeUInt16LE(0, 30);
    central.writeUInt16LE(0, 32);
    central.writeUInt16LE(0, 34);
    central.writeUInt16LE(0, 36);
    central.writeUInt32LE(0, 38);
    central.writeUInt32LE(offset, 42);
    centralParts.push(central, nameBuffer);
    offset += local.length + nameBuffer.length + data.length;
  }

  const centralOffset = offset;
  const centralSize = centralParts.reduce((sum, part) => sum + part.length, 0);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(0, 4);
  end.writeUInt16LE(0, 6);
  end.writeUInt16LE(files.length, 8);
  end.writeUInt16LE(files.length, 10);
  end.writeUInt32LE(centralSize, 12);
  end.writeUInt32LE(centralOffset, 16);
  end.writeUInt16LE(0, 20);

  fs.rmSync(zipPath, { force: true });
  fs.writeFileSync(zipPath, Buffer.concat([...localParts, ...centralParts, end]));
}

try {
  writeZip(buildDir, outDocx);
} catch (error) {
  if (error?.code !== "EBUSY") throw error;
  const fallback = path.join(docsDir, "Calibration_Platform_School_Documentation_Final.docx");
  writeZip(buildDir, fallback);
  console.log(`Target DOCX was locked, wrote fallback: ${fallback}`);
  console.log(fallback);
  process.exit(0);
}

console.log(outDocx);
