import type {
  ApiEnvelope,
  ApiFailure,
  Capabilities,
  Configuration,
  Dataset,
  DatasetPreview,
  Experiment,
  ModelMetadata,
} from "./types";

async function request<T>(url: string, init?: RequestInit): Promise<T> {
  const response = await fetch(url, init);
  if (response.status === 204) return undefined as T;

  const payload = (await response.json()) as ApiEnvelope<T> | ApiFailure;
  if (!response.ok || "error" in payload) {
    const failure = payload as ApiFailure;
    throw new Error(failure.error?.message ?? `Request failed (${response.status})`);
  }
  return (payload as ApiEnvelope<T>).data;
}

export const api = {
  capabilities: () => request<Capabilities>("/api/v1/capabilities"),
  experiments: () => request<Experiment[]>("/api/v1/experiments"),
  experiment: (id: string) =>
    request<Experiment>(`/api/v1/experiments/${encodeURIComponent(id)}`),
  createExperiment: (configuration: Configuration) =>
    request<Experiment>("/api/v1/experiments", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(configuration),
    }),
  datasets: () => request<Dataset[]>("/api/v1/datasets"),
  uploadDataset: (file: File) => {
    const form = new FormData();
    form.append("file", file);
    return request<Dataset>("/api/v1/datasets", { method: "POST", body: form });
  },
  datasetPreview: (id: string) =>
    request<DatasetPreview>(`/api/v1/datasets/${encodeURIComponent(id)}/preview`),
  mapDataset: (
    id: string,
    mapping: {
      label_column: string;
      feature_columns: string[];
      score_column?: string;
      probability_column?: string;
    },
  ) =>
    request<Dataset>(`/api/v1/datasets/${encodeURIComponent(id)}/mapping`, {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(mapping),
    }),
  models: () => request<ModelMetadata[]>("/api/v1/models"),
  deleteModel: (id: string) =>
    request<void>(`/api/v1/models/${encodeURIComponent(id)}`, {
      method: "DELETE",
    }),
};

