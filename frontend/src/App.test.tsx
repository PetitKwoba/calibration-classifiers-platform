import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import axe from "axe-core";
import { App } from "./App";

const completedExperiment = {
  id: "exp-1",
  status: "completed",
  configuration: {
    scenario: "loan",
    classifier: "logistic_regression",
    calibrator: "platt",
  },
  result: {
    classes: [0, 1],
    baseline_metrics: {
      accuracy: 0.8,
      brier: 0.2,
      log_loss: 0.6,
      classwise_ece: [[0, 0.1], [1, 0.12]],
    },
    calibrated_metrics: {
      accuracy: 0.82,
      brier: 0.16,
      log_loss: 0.5,
      classwise_ece: [[0, 0.06], [1, 0.07]],
    },
    reliability: [
      [0, [[0.2, 0.1], [0.8, 0.9]]],
      [1, [[0.2, 0.1], [0.8, 0.9]]],
    ],
    confidence_histogram: [[0.5, 0.6, 8], [0.8, 0.9, 14]],
    confusion_matrix: [[0, [[0, 18], [1, 2]]], [1, [[0, 3], [1, 17]]]],
  },
};

function response(data: unknown, status = 200) {
  return Promise.resolve(
    new Response(JSON.stringify({ data }), {
      status,
      headers: { "Content-Type": "application/json" },
    }),
  );
}

beforeEach(() => {
  vi.stubGlobal(
    "fetch",
    vi.fn((input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input);
      if (url.endsWith("/capabilities")) {
        return response({
          classifiers: ["logistic_regression", "naive_bayes", "decision_tree",
            "random_forest", "linear_svm", "gradient_boosting", "neural_network"],
          calibrators: ["none", "platt", "isotonic", "temperature",
            "histogram_equal_width", "histogram_equal_frequency"],
          scenarios: ["loan", "triage", "fraud"],
        });
      }
      if (url.endsWith("/experiments") && init?.method === "POST") {
        return response({ id: "exp-2", status: "queued" }, 202);
      }
      if (url.endsWith("/experiments")) return response([completedExperiment]);
      if (url.endsWith("/experiments/exp-1")) return response(completedExperiment);
      if (url.endsWith("/datasets") && init?.method === "POST") {
        return response({
          id: "data-1",
          name: "sample.csv",
          status: "unmapped",
          columns: ["x1", "x2", "label"],
          row_count: 2,
        }, 201);
      }
      if (url.endsWith("/datasets/data-1/preview")) {
        return response({
          id: "data-1",
          name: "sample.csv",
          status: "unmapped",
          columns: ["x1", "x2", "label"],
          row_count: 2,
          rows: [["1", "2", "0"], ["3", "4", "1"]],
        });
      }
      if (url.endsWith("/datasets/data-1/mapping")) {
        return response({
          id: "data-1",
          name: "sample.csv",
          status: "ready",
          columns: ["x1", "x2", "label"],
          row_count: 2,
        });
      }
      if (url.endsWith("/models") && init?.method === "DELETE") {
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      if (url.endsWith("/models")) {
        return response([{ id: "exp-1", algorithm: "logistic_regression",
          classes: [0, 1], feature_count: 5 }]);
      }
      return response([]);
    }),
  );
});

afterEach(() => {
  vi.unstubAllGlobals();
});

describe("calibration dashboard", () => {
  it("shows recent experiments and primary workflow", async () => {
    render(<App initialPath="/" />);
    expect((await screen.findAllByRole("heading", { name: /calibration workspace/i }))[0])
      .toBeInTheDocument();
    expect(screen.getAllByRole("link", { name: /new experiment/i })[0])
      .toBeInTheDocument();
    expect(await screen.findByText("logistic regression")).toBeInTheDocument();
  });

  it("creates a synthetic experiment from labeled controls", async () => {
    const user = userEvent.setup();
    render(<App initialPath="/experiments/new" />);
    await screen.findByRole("heading", { name: /configure experiment/i, level: 1 });
    await user.selectOptions(screen.getByLabelText(/^Scenario$/i), "fraud");
    await user.selectOptions(screen.getByLabelText(/^Classifier$/i), "random_forest");
    await user.selectOptions(screen.getByLabelText(/^Calibration method$/i), "temperature");
    await user.click(screen.getAllByRole("button", { name: /run experiment/i })[0]);
    await waitFor(() => {
      expect(fetch).toHaveBeenCalledWith(
        "/api/v1/experiments",
        expect.objectContaining({ method: "POST" }),
      );
    });
    expect(await screen.findByRole("status")).toHaveTextContent(/queued/i);
  });

  it("uploads, previews, and maps a CSV before queuing", async () => {
    const user = userEvent.setup();
    render(<App initialPath="/experiments/new" />);
    await screen.findByRole("heading", { name: /configure experiment/i, level: 1 });
    await user.click(screen.getAllByLabelText(/upload csv/i)[0]);
    await user.upload(
      screen.getAllByLabelText(/csv dataset/i)[0],
      new File(["x1,x2,label\n1,2,0\n3,4,1"], "sample.csv", {
        type: "text/csv",
      }),
    );
    expect(await screen.findByRole("table", { name: /uploaded dataset preview/i }))
      .toBeInTheDocument();
    await user.click(screen.getAllByRole("button", { name: /run experiment/i })[0]);
    await waitFor(() =>
      expect(fetch).toHaveBeenCalledWith(
        "/api/v1/datasets/data-1/mapping",
        expect.objectContaining({ method: "PATCH" }),
      ),
    );
  });

  it("shows an empty-state call to action", async () => {
    vi.mocked(fetch).mockImplementation((input: RequestInfo | URL) => {
      if (String(input).endsWith("/experiments")) return response([]);
      return response([]);
    });
    render(<App initialPath="/" />);
    expect((await screen.findAllByRole("heading", { name: /no experiments yet/i }))[0])
      .toBeInTheDocument();
    expect(screen.getAllByRole("link", { name: /configure an experiment/i })[0])
      .toBeInTheDocument();
  });

  it("announces API failures", async () => {
    vi.mocked(fetch).mockRejectedValue(new Error("API unavailable"));
    render(<App initialPath="/" />);
    expect(await screen.findByRole("alert")).toHaveTextContent("API unavailable");
  });

  it("renders accessible result charts with equivalent tables", async () => {
    render(<App initialPath="/experiments/exp-1" />);
    expect((await screen.findAllByRole("heading", { name: /experiment results/i }))[0])
      .toBeInTheDocument();
    expect(screen.getByText(/reliability diagram/i)).toBeInTheDocument();
    expect(screen.getByRole("table", { name: /reliability data/i }))
      .toBeInTheDocument();
    expect(screen.getByRole("table", { name: /confusion matrix/i }))
      .toBeInTheDocument();
    expect(screen.getByLabelText(/^Class$/i)).toBeInTheDocument();
  });

  it("lists and deletes persisted models", async () => {
    const user = userEvent.setup();
    render(<App initialPath="/models" />);
    expect((await screen.findAllByRole("heading", { name: /model library/i }))[0])
      .toBeInTheDocument();
    await waitFor(() => {
      expect(screen.getAllByRole("button", { name: /delete model/i })).not.toHaveLength(0);
    });
    await user.click(screen.getAllByRole("button", { name: /delete model/i })[0]);
    await waitFor(() =>
      expect(fetch).toHaveBeenCalledWith(
        "/api/v1/models/exp-1",
        expect.objectContaining({ method: "DELETE" }),
      ),
    );
  });

  it("has no critical or serious automated accessibility violations", async () => {
    render(<App initialPath="/" />);
    await screen.findAllByRole("heading", { name: /calibration workspace/i });
    const results = await axe.run(document.body);
    expect(
      results.violations.filter((violation) =>
        ["critical", "serious"].includes(violation.impact ?? ""),
      ),
    ).toEqual([]);
  });
});
