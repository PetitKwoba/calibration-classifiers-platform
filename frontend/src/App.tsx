import { useEffect, useId, useState, type FormEvent } from "react";
import {
  QueryClient,
  QueryClientProvider,
  useMutation,
  useQuery,
  useQueryClient,
} from "@tanstack/react-query";
import {
  Activity,
  BarChart3,
  Database,
  Download,
  FlaskConical,
  Menu,
  Plus,
  Trash2,
  X,
} from "lucide-react";
import {
  BrowserRouter,
  Link,
  MemoryRouter,
  Navigate,
  Route,
  Routes,
  useLocation,
  useNavigate,
  useParams,
} from "react-router-dom";
import {
  Bar,
  BarChart,
  CartesianGrid,
  Legend,
  Line,
  LineChart,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from "recharts";
import { api } from "./api";
import type {
  Capabilities,
  Configuration,
  Dataset,
  Experiment,
  ExperimentResult,
  Metrics,
} from "./types";
import "./styles.css";

const formatLabel = (value: string) =>
  value.replaceAll("_", " ").replaceAll("-", " ");
const formatMetric = (value: number) => value.toFixed(3);

function StatusPill({ status }: { status: Experiment["status"] }) {
  return <span className={`status status--${status}`}>{status}</span>;
}

function ErrorNotice({ error }: { error: unknown }) {
  return (
    <div className="notice notice--error" role="alert">
      {error instanceof Error ? error.message : "Something went wrong."}
    </div>
  );
}

function Loading({ label = "Loading workspace" }: { label?: string }) {
  return (
    <div className="loading" role="status" aria-live="polite">
      <span className="loading__mark" aria-hidden="true" />
      {label}
    </div>
  );
}

function RouteFocus() {
  const location = useLocation();
  useEffect(() => {
    const heading = document.querySelector<HTMLElement>("main h1");
    heading?.setAttribute("tabindex", "-1");
    heading?.focus();
  }, [location.pathname]);
  return null;
}

function Shell() {
  const [menuOpen, setMenuOpen] = useState(false);
  const location = useLocation();
  useEffect(() => setMenuOpen(false), [location.pathname]);

  return (
    <div className="app-shell">
      <a className="skip-link" href="#main-content">Skip to content</a>
      <aside className={`sidebar ${menuOpen ? "sidebar--open" : ""}`}>
        <div className="brand">
          <span className="brand__mark" aria-hidden="true">C</span>
          <span>
            <strong>Calibration</strong>
            <small>Workspace</small>
          </span>
        </div>
        <nav aria-label="Primary navigation">
          <Link to="/" className={location.pathname === "/" ? "active" : ""}>
            <Activity aria-hidden="true" /> Experiments
          </Link>
          <Link
            to="/experiments/new"
            className={location.pathname === "/experiments/new" ? "active" : ""}
          >
            <Plus aria-hidden="true" /> New experiment
          </Link>
          <Link
            to="/models"
            className={location.pathname === "/models" ? "active" : ""}
          >
            <Database aria-hidden="true" /> Model library
          </Link>
        </nav>
        <p className="sidebar__context">
          Educational calibration analysis using Common Lisp.
        </p>
      </aside>
      <header className="mobile-header">
        <button
          type="button"
          className="icon-button"
          aria-label={menuOpen ? "Close navigation" : "Open navigation"}
          aria-expanded={menuOpen}
          onClick={() => setMenuOpen((open) => !open)}
        >
          {menuOpen ? <X aria-hidden="true" /> : <Menu aria-hidden="true" />}
        </button>
        <strong>Calibration Workspace</strong>
      </header>
      <main id="main-content">
        <RouteFocus />
        <Routes>
          <Route path="/" element={<Dashboard />} />
          <Route path="/experiments/new" element={<ExperimentWizard />} />
          <Route path="/experiments/:id" element={<ExperimentDetail />} />
          <Route path="/models" element={<ModelLibrary />} />
          <Route path="*" element={<Navigate to="/" replace />} />
        </Routes>
      </main>
    </div>
  );
}

function Dashboard() {
  const experiments = useQuery({
    queryKey: ["experiments"],
    queryFn: api.experiments,
    refetchInterval: (query) =>
      query.state.data?.some((item) =>
        ["queued", "running"].includes(item.status),
      ) ? 1500 : false,
  });

  return (
    <div className="page">
      <div className="page-heading">
        <div>
          <p className="eyebrow">Probability reliability</p>
          <h1>Calibration workspace</h1>
          <p>Compare confidence with observed outcomes across Kenyan scenarios.</p>
        </div>
        <Link className="button button--primary" to="/experiments/new">
          <Plus aria-hidden="true" /> New experiment
        </Link>
      </div>

      {experiments.isLoading && <Loading />}
      {experiments.error && <ErrorNotice error={experiments.error} />}
      {experiments.data && experiments.data.length === 0 && (
        <section className="empty-state">
          <FlaskConical aria-hidden="true" />
          <h2>No experiments yet</h2>
          <p>Run a synthetic scenario or upload a CSV dataset to begin.</p>
          <Link className="button button--primary" to="/experiments/new">
            Configure an experiment
          </Link>
        </section>
      )}
      {experiments.data && experiments.data.length > 0 && (
        <section aria-labelledby="recent-title">
          <div className="section-heading">
            <h2 id="recent-title">Recent experiments</h2>
            <span>{experiments.data.length} total</span>
          </div>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>Scenario/data</th>
                  <th>Classifier</th>
                  <th>Calibration</th>
                  <th>Status</th>
                  <th><span className="sr-only">Open</span></th>
                </tr>
              </thead>
              <tbody>
                {experiments.data.map((experiment) => (
                  <tr key={experiment.id}>
                    <td>{formatLabel(
                      experiment.configuration.scenario ??
                      experiment.configuration.dataset_id ??
                      "uploaded dataset",
                    )}</td>
                    <td>{formatLabel(experiment.configuration.classifier)}</td>
                    <td>{formatLabel(experiment.configuration.calibrator)}</td>
                    <td><StatusPill status={experiment.status} /></td>
                    <td>
                      <Link to={`/experiments/${experiment.id}`}>
                        View results
                      </Link>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      )}
    </div>
  );
}

function Field({
  label,
  id,
  hint,
  children,
}: {
  label: string;
  id: string;
  hint?: string;
  children: React.ReactNode;
}) {
  return (
    <div className="field">
      <label htmlFor={id}>{label}</label>
      {children}
      {hint && <small id={`${id}-hint`}>{hint}</small>}
    </div>
  );
}

function ExperimentWizard() {
  const navigate = useNavigate();
  const queryClient = useQueryClient();
  const [source, setSource] = useState<"synthetic" | "upload">("synthetic");
  const [scenario, setScenario] = useState("loan");
  const [classifier, setClassifier] = useState("logistic_regression");
  const [calibrator, setCalibrator] = useState("platt");
  const [bins, setBins] = useState(10);
  const [seed, setSeed] = useState(2402313);
  const [iterations, setIterations] = useState(200);
  const [dataset, setDataset] = useState<Dataset | null>(null);
  const [labelColumn, setLabelColumn] = useState("");
  const [featureColumns, setFeatureColumns] = useState<string[]>([]);
  const [status, setStatus] = useState("");
  const groupId = useId();

  const capabilities = useQuery({
    queryKey: ["capabilities"],
    queryFn: api.capabilities,
  });
  const preview = useQuery({
    queryKey: ["dataset-preview", dataset?.id],
    queryFn: () => api.datasetPreview(dataset!.id),
    enabled: Boolean(dataset),
  });
  const upload = useMutation({
    mutationFn: api.uploadDataset,
    onSuccess: (uploaded) => {
      setDataset(uploaded);
      setLabelColumn(uploaded.columns.at(-1) ?? "");
      setFeatureColumns(uploaded.columns.slice(0, -1));
      setStatus(`Uploaded ${uploaded.name}. Map its columns before running.`);
    },
  });
  const create = useMutation({
    mutationFn: api.createExperiment,
    onSuccess: (experiment) => {
      setStatus(`Experiment ${experiment.status}.`);
      void queryClient.invalidateQueries({ queryKey: ["experiments"] });
      window.setTimeout(() => navigate(`/experiments/${experiment.id}`), 500);
    },
  });

  async function handleSubmit(event: FormEvent) {
    event.preventDefault();
    try {
      let datasetId: string | undefined;
      if (source === "upload") {
        if (!dataset) throw new Error("Upload a CSV dataset first.");
        if (!labelColumn || featureColumns.length === 0) {
          throw new Error("Select a label and at least one feature column.");
        }
        await api.mapDataset(dataset.id, {
          label_column: labelColumn,
          feature_columns: featureColumns,
        });
        datasetId = dataset.id;
      }
      const configuration: Configuration = {
        classifier,
        calibrator,
        bins,
        seed,
        iterations,
        ratios: [0.6, 0.2, 0.2],
        ...(source === "synthetic" ? { scenario } : { dataset_id: datasetId }),
      };
      create.mutate(configuration);
    } catch (error) {
      setStatus(error instanceof Error ? error.message : "Could not run experiment.");
    }
  }

  if (capabilities.isLoading) return <Loading label="Loading experiment options" />;
  if (capabilities.error) return <ErrorNotice error={capabilities.error} />;
  const options = capabilities.data as Capabilities;

  return (
    <div className="page page--narrow">
      <div className="page-heading">
        <div>
          <p className="eyebrow">New analysis</p>
          <h1>Configure experiment</h1>
          <p>Training, calibration, and evaluation remain strictly separated.</p>
        </div>
      </div>
      <form className="wizard" onSubmit={handleSubmit}>
        <fieldset>
          <legend>1. Choose data</legend>
          <div className="segmented" role="radiogroup" aria-labelledby={groupId}>
            <span id={groupId} className="sr-only">Data source</span>
            <label>
              <input
                type="radio"
                name="source"
                checked={source === "synthetic"}
                onChange={() => setSource("synthetic")}
              />
              Synthetic scenario
            </label>
            <label>
              <input
                type="radio"
                name="source"
                checked={source === "upload"}
                onChange={() => setSource("upload")}
              />
              Upload CSV
            </label>
          </div>
          {source === "synthetic" ? (
            <Field label="Scenario" id="scenario">
              <select
                id="scenario"
                value={scenario}
                onChange={(event) => setScenario(event.target.value)}
              >
                {options.scenarios.map((item) => (
                  <option key={item} value={item}>{formatLabel(item)}</option>
                ))}
              </select>
            </Field>
          ) : (
            <div className="upload-panel">
              <Field
                label="CSV dataset"
                id="dataset-file"
                hint="Maximum 10 MB and 10,000 rows."
              >
                <input
                  id="dataset-file"
                  type="file"
                  accept=".csv,text/csv"
                  aria-describedby="dataset-file-hint"
                  onChange={(event) => {
                    const file = event.target.files?.[0];
                    if (file) upload.mutate(file);
                  }}
                />
              </Field>
              {upload.error && <ErrorNotice error={upload.error} />}
              {dataset && (
                <>
                  <div className="mapping-grid">
                    <Field label="Label column" id="label-column">
                      <select
                        id="label-column"
                        value={labelColumn}
                        onChange={(event) => setLabelColumn(event.target.value)}
                      >
                        {dataset.columns.map((column) => (
                          <option key={column}>{column}</option>
                        ))}
                      </select>
                    </Field>
                    <fieldset className="checkbox-group">
                      <legend>Feature columns</legend>
                      {dataset.columns
                        .filter((column) => column !== labelColumn)
                        .map((column) => (
                          <label key={column}>
                            <input
                              type="checkbox"
                              checked={featureColumns.includes(column)}
                              onChange={(event) =>
                                setFeatureColumns((current) =>
                                  event.target.checked
                                    ? [...current, column]
                                    : current.filter((item) => item !== column),
                                )
                              }
                            />
                            {column}
                          </label>
                        ))}
                    </fieldset>
                  </div>
                  {preview.isLoading && <Loading label="Loading CSV preview" />}
                  {preview.error && <ErrorNotice error={preview.error} />}
                  {preview.data && (
                    <div className="table-wrap preview-table">
                      <table aria-label="Uploaded dataset preview">
                        <thead>
                          <tr>{preview.data.columns.map((column) => (
                            <th key={column}>{column}</th>
                          ))}</tr>
                        </thead>
                        <tbody>{preview.data.rows.map((row, rowIndex) => (
                          <tr key={rowIndex}>{row.map((value, columnIndex) => (
                            <td key={`${rowIndex}-${preview.data.columns[columnIndex]}`}>
                              {value}
                            </td>
                          ))}</tr>
                        ))}</tbody>
                      </table>
                    </div>
                  )}
                </>
              )}
            </div>
          )}
        </fieldset>

        <fieldset>
          <legend>2. Select methods</legend>
          <div className="form-grid">
            <Field label="Classifier" id="classifier">
              <select
                id="classifier"
                value={classifier}
                onChange={(event) => setClassifier(event.target.value)}
              >
                {options.classifiers.map((item) => (
                  <option key={item} value={item}>{formatLabel(item)}</option>
                ))}
              </select>
            </Field>
            <Field label="Calibration method" id="calibrator">
              <select
                id="calibrator"
                value={calibrator}
                onChange={(event) => setCalibrator(event.target.value)}
              >
                {options.calibrators.map((item) => (
                  <option key={item} value={item}>{formatLabel(item)}</option>
                ))}
              </select>
            </Field>
          </div>
        </fieldset>

        <fieldset>
          <legend>3. Reproducibility settings</legend>
          <div className="form-grid form-grid--three">
            <Field label="Reliability bins" id="bins">
              <input
                id="bins"
                type="number"
                min="2"
                max="50"
                value={bins}
                onChange={(event) => setBins(event.target.valueAsNumber)}
              />
            </Field>
            <Field label="Seed" id="seed">
              <input
                id="seed"
                type="number"
                value={seed}
                onChange={(event) => setSeed(event.target.valueAsNumber)}
              />
            </Field>
            <Field label="Training iterations" id="iterations">
              <input
                id="iterations"
                type="number"
                min="1"
                max="5000"
                value={iterations}
                onChange={(event) => setIterations(event.target.valueAsNumber)}
              />
            </Field>
          </div>
          <p className="split-note">
            Split: <strong>60%</strong> training · <strong>20%</strong> calibration ·
            <strong> 20%</strong> evaluation
          </p>
        </fieldset>
        {(create.error || upload.error) && (
          <ErrorNotice error={create.error ?? upload.error} />
        )}
        {status && <div className="notice" role="status" aria-live="polite">{status}</div>}
        <div className="form-actions">
          <Link className="button button--secondary" to="/">Cancel</Link>
          <button
            className="button button--primary"
            type="submit"
            disabled={create.isPending || upload.isPending}
          >
            <FlaskConical aria-hidden="true" />
            {create.isPending ? "Queuing…" : "Run experiment"}
          </button>
        </div>
      </form>
    </div>
  );
}

function MetricComparison({
  baseline,
  calibrated,
}: {
  baseline: Metrics;
  calibrated: Metrics;
}) {
  const metrics: Array<[string, keyof Pick<Metrics, "accuracy" | "brier" | "log_loss">, boolean]> = [
    ["Accuracy", "accuracy", true],
    ["Brier score", "brier", false],
    ["Log-loss", "log_loss", false],
  ];
  return (
    <div className="metric-grid">
      {metrics.map(([label, key, higherIsBetter]) => {
        const delta = calibrated[key] - baseline[key];
        const improved = higherIsBetter ? delta >= 0 : delta <= 0;
        return (
          <article className="metric" key={key}>
            <span>{label}</span>
            <strong>{formatMetric(calibrated[key])}</strong>
            <small className={improved ? "delta delta--good" : "delta delta--bad"}>
              {delta >= 0 ? "+" : ""}{formatMetric(delta)} from baseline
            </small>
          </article>
        );
      })}
    </div>
  );
}

function ReliabilityPanel({ result }: { result: ExperimentResult }) {
  const [selectedClass, setSelectedClass] = useState(String(result.classes[0]));
  const entry = result.reliability.find(
    ([className]) => String(className) === selectedClass,
  ) ?? result.reliability[0];
  const points = (entry?.[1] ?? []).map(([confidence, accuracy]) => ({
    confidence,
    accuracy,
    perfect: confidence,
  }));

  return (
    <section className="panel" aria-labelledby="reliability-title">
      <div className="panel__heading">
        <div>
          <p className="eyebrow">Confidence vs outcomes</p>
          <h2 id="reliability-title">Reliability diagram</h2>
        </div>
        <Field label="Class" id="reliability-class">
          <select
            id="reliability-class"
            value={selectedClass}
            onChange={(event) => setSelectedClass(event.target.value)}
          >
            {result.classes.map((className) => (
              <option key={String(className)} value={String(className)}>
                {String(className)}
              </option>
            ))}
          </select>
        </Field>
      </div>
      <div className="chart" aria-hidden="true">
        <ResponsiveContainer width="100%" height={300}>
          <LineChart data={points} margin={{ top: 12, right: 16, left: 4, bottom: 8 }}>
            <CartesianGrid strokeDasharray="3 3" />
            <XAxis dataKey="confidence" domain={[0, 1]} type="number" />
            <YAxis domain={[0, 1]} />
            <Tooltip />
            <Legend />
            <Line
              name="Perfect calibration"
              dataKey="perfect"
              stroke="#829ab1"
              strokeDasharray="6 5"
              dot={false}
            />
            <Line
              name="Observed accuracy"
              dataKey="accuracy"
              stroke="#087f8c"
              strokeWidth={3}
            />
          </LineChart>
        </ResponsiveContainer>
      </div>
      <div className="table-wrap table-wrap--compact">
        <table aria-label="Reliability data">
          <thead><tr><th>Confidence</th><th>Observed accuracy</th></tr></thead>
          <tbody>
            {points.map((point) => (
              <tr key={`${point.confidence}-${point.accuracy}`}>
                <td>{formatMetric(point.confidence)}</td>
                <td>{formatMetric(point.accuracy)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </section>
  );
}

function HistogramPanel({ result }: { result: ExperimentResult }) {
  const data = result.confidence_histogram.map(([lower, upper, count]) => ({
    range: `${lower.toFixed(1)}–${upper.toFixed(1)}`,
    count,
  }));
  return (
    <section className="panel" aria-labelledby="histogram-title">
      <div className="panel__heading">
        <div>
          <p className="eyebrow">Prediction distribution</p>
          <h2 id="histogram-title">Confidence histogram</h2>
        </div>
      </div>
      <div className="chart" aria-hidden="true">
        <ResponsiveContainer width="100%" height={260}>
          <BarChart data={data}>
            <CartesianGrid strokeDasharray="3 3" />
            <XAxis dataKey="range" />
            <YAxis allowDecimals={false} />
            <Tooltip />
            <Bar dataKey="count" name="Predictions" fill="#d97706" />
          </BarChart>
        </ResponsiveContainer>
      </div>
      <table className="sr-only-table" aria-label="Confidence histogram data">
        <thead><tr><th>Confidence range</th><th>Predictions</th></tr></thead>
        <tbody>{data.map((row) => (
          <tr key={row.range}><td>{row.range}</td><td>{row.count}</td></tr>
        ))}</tbody>
      </table>
    </section>
  );
}

function ConfusionMatrix({ result }: { result: ExperimentResult }) {
  const predicted = result.classes;
  return (
    <section className="panel" aria-labelledby="matrix-title">
      <div className="panel__heading">
        <div>
          <p className="eyebrow">Classification decisions</p>
          <h2 id="matrix-title">Confusion matrix</h2>
        </div>
      </div>
      <div className="table-wrap">
        <table aria-label="Confusion matrix">
          <thead>
            <tr>
              <th>Actual \ Predicted</th>
              {predicted.map((className) => <th key={String(className)}>{String(className)}</th>)}
            </tr>
          </thead>
          <tbody>
            {result.confusion_matrix.map(([actual, values]) => (
              <tr key={String(actual)}>
                <th>{String(actual)}</th>
                {predicted.map((className) => (
                  <td key={String(className)}>
                    {values.find(([name]) => String(name) === String(className))?.[1] ?? 0}
                  </td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </section>
  );
}

function ExperimentDetail() {
  const { id = "" } = useParams();
  const experiment = useQuery({
    queryKey: ["experiment", id],
    queryFn: () => api.experiment(id),
    refetchInterval: (query) =>
      ["queued", "running"].includes(query.state.data?.status ?? "") ? 1000 : false,
  });

  if (experiment.isLoading) return <Loading label="Loading experiment" />;
  if (experiment.error) return <ErrorNotice error={experiment.error} />;
  const item = experiment.data as Experiment;

  return (
    <div className="page">
      <div className="page-heading">
        <div>
          <p className="eyebrow">Experiment {item.id.slice(0, 8)}</p>
          <h1>Experiment results</h1>
          <p>
            {formatLabel(item.configuration.classifier)} with{" "}
            {formatLabel(item.configuration.calibrator)}
          </p>
        </div>
        <StatusPill status={item.status} />
      </div>
      {["queued", "running"].includes(item.status) && (
        <Loading label={`Experiment ${item.status}`} />
      )}
      {item.status === "failed" && <ErrorNotice error={new Error(item.error ?? "Experiment failed.")} />}
      {item.status === "completed" && item.result && (
        <>
          <MetricComparison
            baseline={item.result.baseline_metrics}
            calibrated={item.result.calibrated_metrics}
          />
          <div className="download-actions">
            <a className="button button--secondary" href={`/api/v1/experiments/${id}/reports?format=csv`}>
              <Download aria-hidden="true" /> CSV report
            </a>
            <a className="button button--secondary" href={`/api/v1/experiments/${id}/reports?format=json`}>
              <Download aria-hidden="true" /> JSON report
            </a>
          </div>
          <ReliabilityPanel result={item.result} />
          <div className="panel-grid">
            <HistogramPanel result={item.result} />
            <ConfusionMatrix result={item.result} />
          </div>
        </>
      )}
    </div>
  );
}

function ModelLibrary() {
  const queryClient = useQueryClient();
  const models = useQuery({ queryKey: ["models"], queryFn: api.models });
  const remove = useMutation({
    mutationFn: api.deleteModel,
    onSuccess: () => void queryClient.invalidateQueries({ queryKey: ["models"] }),
  });

  return (
    <div className="page">
      <div className="page-heading">
        <div>
          <p className="eyebrow">Reusable artifacts</p>
          <h1>Model library</h1>
          <p>Inspect or download validated classifier models.</p>
        </div>
      </div>
      {models.isLoading && <Loading label="Loading models" />}
      {models.error && <ErrorNotice error={models.error} />}
      {remove.error && <ErrorNotice error={remove.error} />}
      {models.data && models.data.length === 0 && (
        <section className="empty-state">
          <Database aria-hidden="true" />
          <h2>No saved models</h2>
          <p>Every completed experiment stores its validated model here.</p>
        </section>
      )}
      {models.data && models.data.length > 0 && (
        <div className="model-grid">
          {models.data.map((model) => (
            <article className="model-row" key={model.id}>
              <div className="model-row__icon"><BarChart3 aria-hidden="true" /></div>
              <div>
                <h2>{formatLabel(model.algorithm)}</h2>
                <p>{model.feature_count} features · {model.classes.length} classes</p>
                <code>{model.id.slice(0, 12)}</code>
              </div>
              <div className="model-row__actions">
                <a
                  className="icon-button"
                  aria-label={`Download ${formatLabel(model.algorithm)} model`}
                  href={`/api/v1/models/${model.id}/download`}
                >
                  <Download aria-hidden="true" />
                </a>
                <button
                  className="icon-button icon-button--danger"
                  type="button"
                  aria-label="Delete model"
                  onClick={() => remove.mutate(model.id)}
                  disabled={remove.isPending}
                >
                  <Trash2 aria-hidden="true" />
                </button>
              </div>
            </article>
          ))}
        </div>
      )}
    </div>
  );
}

export function App({ initialPath }: { initialPath?: string }) {
  const [queryClient] = useState(
    () => new QueryClient({
      defaultOptions: { queries: { retry: false }, mutations: { retry: false } },
    }),
  );
  const content = (
    <QueryClientProvider client={queryClient}>
      <Shell />
    </QueryClientProvider>
  );
  return initialPath
    ? <MemoryRouter initialEntries={[initialPath]}>{content}</MemoryRouter>
    : <BrowserRouter>{content}</BrowserRouter>;
}
