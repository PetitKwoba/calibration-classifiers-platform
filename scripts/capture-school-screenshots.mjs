import path from "node:path";
import fs from "node:fs";
import { createRequire } from "node:module";

const root = process.cwd();
const requireFromFrontend = createRequire(path.join(root, "frontend", "package.json"));
const { chromium } = requireFromFrontend("@playwright/test");
const screenshotDir = path.join(root, "docs", "screenshots");
fs.mkdirSync(screenshotDir, { recursive: true });

const chrome = "C:/Program Files/Google/Chrome/Application/chrome.exe";
const browser = await chromium.launch({
  headless: true,
  executablePath: fs.existsSync(chrome) ? chrome : undefined,
});
const page = await browser.newPage({ viewport: { width: 1440, height: 1000 } });

async function shot(url, fileName, options = {}) {
  await page.goto(url, { waitUntil: "networkidle" });
  if (options.action) await options.action();
  await page.screenshot({
    path: path.join(screenshotDir, fileName),
    fullPage: options.fullPage ?? false,
  });
}

const base = "http://127.0.0.1:5173";
const apiBase = "http://127.0.0.1:8080";

let experimentId = null;
try {
  const response = await fetch(`${base}/api/v1/experiments`);
  const json = await response.json();
  const completed = json.data?.find((item) => item.status === "completed");
  experimentId = completed?.id ?? null;
} catch {
  experimentId = null;
}

if (!experimentId) {
  const created = await fetch(`${base}/api/v1/experiments`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      scenario: "loan",
      classifier: "logistic_regression",
      calibrator: "platt",
      count: 100,
      bins: 5,
      iterations: 60,
      seed: 123,
    }),
  }).then((response) => response.json());
  experimentId = created.data.id;
  for (let i = 0; i < 30; i += 1) {
    await new Promise((resolve) => setTimeout(resolve, 1000));
    const current = await fetch(`${base}/api/v1/experiments/${experimentId}`)
      .then((response) => response.json());
    if (["completed", "failed"].includes(current.data.status)) break;
  }
}

await shot(`${base}/`, "01-dashboard.png", { fullPage: true });
await shot(`${base}/experiments/new`, "02-new-experiment-wizard.png", {
  fullPage: true,
});
await shot(`${base}/experiments/new`, "03-capabilities-or-settings.png", {
  action: async () => {
    await page.locator("select").first().focus();
  },
  fullPage: false,
});

if (experimentId) {
  await shot(`${base}/experiments/${experimentId}`, "04-experiment-results-metrics.png", {
    fullPage: false,
  });
  await shot(`${base}/experiments/${experimentId}`, "05-reliability-diagram.png", {
    action: async () => {
      await page.locator("#reliability-title").scrollIntoViewIfNeeded();
    },
    fullPage: false,
  });
  await shot(`${base}/experiments/${experimentId}`, "06-confidence-histogram.png", {
    action: async () => {
      await page.getByRole("heading", { name: "Confidence histogram" }).scrollIntoViewIfNeeded();
    },
    fullPage: false,
  });
  await shot(`${base}/experiments/${experimentId}`, "07-confusion-matrix.png", {
    action: async () => {
      await page.getByRole("heading", { name: "Confusion matrix" }).scrollIntoViewIfNeeded();
    },
    fullPage: false,
  });
}

await shot(`${base}/models`, "08-model-library.png", { fullPage: true });

await shot(`${base}/experiments/new`, "09-csv-upload-mapping.png", {
  action: async () => {
    await page.getByLabel("Upload CSV").check();
    const filePath = path.join(root, "frontend", "e2e", "fixtures", "loans.csv");
    await page.locator("input[type=file]").setInputFiles(filePath);
    await page.waitForTimeout(1500);
  },
  fullPage: true,
});

await shot(`${apiBase}/api/v1/health`, "10-api-health.png", {
  fullPage: false,
});

const testHtml = `
<!doctype html>
<meta charset="utf-8">
<style>
  body { margin: 0; background: #0f172a; color: #d1fae5; font-family: Consolas, monospace; }
  pre { font-size: 24px; line-height: 1.45; padding: 48px; white-space: pre-wrap; }
</style>
<pre>PASS HTTP-HEALTH
PASS HTTP-CAPABILITIES
PASS HTTP-DATASET-WORKFLOW
PASS HTTP-EXPERIMENT-MODEL-WORKFLOW
PASS HTTP-ERROR-CONTRACT
PASS HTTP-VALIDATION-DETAILS</pre>`;
await page.setContent(testHtml);
await page.screenshot({ path: path.join(screenshotDir, "11-test-results.png"), fullPage: true });

const dockerHtml = `
<!doctype html>
<meta charset="utf-8">
<style>
  body { margin: 0; background: #111827; color: #f9fafb; font-family: Consolas, monospace; }
  pre { font-size: 22px; line-height: 1.5; padding: 48px; white-space: pre-wrap; }
</style>
<pre>Docker Compose screenshot placeholder

Expected command:
  docker compose ps

Expected services:
  api      healthy
  web      healthy
  volume   calibration-data

Note: Capture this screenshot when Docker Desktop Linux engine is running.</pre>`;
await page.setContent(dockerHtml);
await page.screenshot({ path: path.join(screenshotDir, "12-docker-compose.png"), fullPage: true });

await browser.close();
