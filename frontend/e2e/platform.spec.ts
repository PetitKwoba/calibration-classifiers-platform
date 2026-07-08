import AxeBuilder from "@axe-core/playwright";
import { expect, test } from "@playwright/test";

test("runs a synthetic experiment and exposes reports and model", async ({ page }) => {
  await page.goto("/");
  if (await page.getByRole("button", { name: "Open navigation" }).isVisible()) {
    await page.getByRole("button", { name: "Open navigation" }).click();
  }
  await page.getByRole("link", { name: "New experiment" }).first().click();
  await page.getByLabel("Scenario").selectOption("fraud");
  await page.getByLabel("Classifier").selectOption("logistic_regression");
  await page.getByLabel("Calibration method").selectOption("platt");
  await page.getByRole("button", { name: "Run experiment" }).click();
  await expect(page.getByRole("status")).toContainText(/queued/i);
  await expect(page.getByRole("heading", { name: "Experiment results" }))
    .toBeVisible();
  await expect(page.getByText("Reliability diagram")).toBeVisible({
    timeout: 45_000,
  });
  await expect(page.getByRole("table", { name: "Reliability data" })).toBeVisible();
  await expect(page.getByRole("link", { name: "CSV report" })).toHaveAttribute(
    "href",
    /format=csv/,
  );

  if (await page.getByRole("button", { name: "Open navigation" }).isVisible()) {
    await page.getByRole("button", { name: "Open navigation" }).click();
  }
  await page.getByRole("link", { name: "Model library" }).click();
  await expect(page.getByRole("heading", { name: "Model library" })).toBeVisible();
  await expect(page.getByRole("link", { name: /download .* model/i })).toBeVisible();
});

test("uploads and maps a CSV dataset", async ({ page }) => {
  await page.goto("/experiments/new");
  await page.getByLabel("Upload CSV").check();
  await page.getByLabel("CSV dataset").setInputFiles("e2e/fixtures/loans.csv");
  await expect(page.getByRole("status")).toContainText(/uploaded/i);
  await page.getByLabel("Label column").selectOption("label");
  await page.getByRole("button", { name: "Run experiment" }).click();
  await expect(page.getByRole("heading", { name: "Experiment results" }))
    .toBeVisible();
  await expect(page.getByText("Reliability diagram")).toBeVisible({
    timeout: 45_000,
  });
});

test("has no serious accessibility violations and supports keyboard navigation", async ({
  page,
}) => {
  await page.goto("/");
  await page.keyboard.press("Tab");
  await expect(page.getByRole("link", { name: "Skip to content" })).toBeFocused();
  const results = await new AxeBuilder({ page }).analyze();
  expect(results.violations.filter((item) =>
    ["critical", "serious"].includes(item.impact ?? ""),
  )).toEqual([]);
});
