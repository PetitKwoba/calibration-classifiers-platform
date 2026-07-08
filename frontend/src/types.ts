export type Status = "queued" | "running" | "completed" | "failed";

export interface Capabilities {
  classifiers: string[];
  calibrators: string[];
  scenarios: string[];
  max_upload_bytes: number;
  max_rows: number;
  default_split: number[];
}

export interface Configuration {
  scenario?: string;
  dataset_id?: string;
  classifier: string;
  calibrator: string;
  bins?: number;
  seed?: number;
  count?: number;
  iterations?: number;
  ratios?: number[];
}

export interface Metrics {
  accuracy: number;
  auc: number | [string | number, number][];
  brier: number;
  log_loss: number;
  classwise_ece: [string | number, number][];
}

export interface ExperimentResult {
  classes: (string | number)[];
  baseline_metrics: Metrics;
  calibrated_metrics: Metrics;
  reliability: [string | number, [number, number][]][];
  confidence_histogram: [number, number, number][];
  confusion_matrix: [
    string | number,
    [string | number, number][],
  ][];
  split_indices?: {
    training: number[];
    calibration: number[];
    evaluation: number[];
  };
}

export interface Experiment {
  id: string;
  status: Status;
  configuration: Configuration;
  result?: ExperimentResult;
  error?: string;
  created_at?: number;
}

export interface Dataset {
  id: string;
  name: string;
  status: "unmapped" | "ready";
  columns: string[];
  row_count: number;
}

export interface DatasetPreview extends Dataset {
  rows: string[][];
}

export interface ModelMetadata {
  id: string;
  algorithm: string;
  classes: (string | number)[];
  feature_count: number;
  created_at?: number;
}

export interface ApiEnvelope<T> {
  data: T;
}

export interface ApiFailure {
  error: {
    code: string;
    message: string;
    details?: Array<{ field?: string; message: string; code?: string }>;
  };
}

