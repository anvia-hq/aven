import { expect, test } from "@playwright/test";

import { registerUser, revealToast } from "./helpers";

test.describe("providers", () => {
  test("a provider's models can be fetched again, and a failure says why", async ({ page }) => {
    await registerUser(page, "prv", "Provider User");
    await page.request.post("/api/providers", {
      data: { kind: "openai", name: "Work", apiKey: "sk-test-1234" },
    });

    const lists = [["gpt-4o", "o3"], ["gpt-4o", "o3", "gpt-5"], null];
    let asked = 0;
    await page.route("**/api/providers/*/models", (route) => {
      const list = lists[asked++];
      return list
        ? route.fulfill({ json: { models: list, efforts: {} } })
        : route.fulfill({ status: 502, json: { message: "The provider did not answer" } });
    });

    await page.goto("/settings/providers");
    const work = page.getByRole("listitem", { name: "Work" });
    await work.getByRole("button", { name: "Edit" }).click();
    await expect(work.getByRole("combobox", { name: "Model" })).toHaveCount(0);
    const refetch = work.getByRole("button", { name: "Refetch models" });

    await refetch.click();
    await revealToast(page, "Work: 2 models");
    await expect(page.getByText("Work: 2 models")).toBeVisible();

    await refetch.click();
    await revealToast(page, "Work: 3 models");
    await expect(page.getByText("Work: 3 models")).toBeVisible();

    await refetch.click();
    await expect(page.getByText("Could not list the models of Work")).toBeVisible();
    await expect(refetch).toBeEnabled();
    expect(asked).toBe(3);
  });
});

test("the default model is chosen in Settings > Model rather than inside provider cards", async ({
  page,
}) => {
  await registerUser(page, "prm", "Model User");
  const anthropicRes = await page.request.post("/api/providers", {
    data: { kind: "anthropic", name: "Anthropic", apiKey: "sk-ant-test-1234" },
  });
  const openaiRes = await page.request.post("/api/providers", {
    data: { kind: "openai", name: "OpenAI", apiKey: "sk-test-5678" },
  });
  const anthropic = (await anthropicRes.json()) as { id: string };
  const openai = (await openaiRes.json()) as { id: string };

  await page.route("**/api/providers/*/models", (route) => {
    const url = route.request().url();

    if (url.includes(anthropic.id)) {
      return route.fulfill({
        json: {
          models: ["claude-sonnet-5-5"],
          labels: { "claude-sonnet-5-5": "Claude Sonnet 5.5" },
          efforts: {},
        },
      });
    }

    if (url.includes(openai.id)) {
      return route.fulfill({
        json: {
          models: ["gpt-5"],
          labels: { "gpt-5": "GPT-5" },
          efforts: {
            "gpt-5": { options: ["low", "medium", "high"], defaultValue: "medium" },
          },
        },
      });
    }

    return route.fulfill({ json: { models: [], efforts: {} } });
  });

  await page.goto("/settings/providers");
  await expect(page.getByRole("button", { name: "Make default" })).toHaveCount(0);

  await page
    .getByRole("navigation", { name: "Settings" })
    .getByRole("link", { name: "Model" })
    .click();
  await expect(page).toHaveURL(/\/settings\/model$/);
  await page.getByRole("button", { name: "Default model" }).click();
  await page.getByRole("option", { name: "GPT-5" }).click();
  await expect(page.getByRole("button", { name: "Default model" })).toContainText("GPT-5");
  await page.getByRole("button", { name: "High", exact: true }).click();

  await expect
    .poll(async () => {
      const list = (await (await page.request.get("/api/providers")).json()) as {
        id: string;
        isDefault: boolean;
        modelId: string | null;
        reasoningEffort: string | null;
      }[];
      const selected = list.find((item) => item.id === openai.id);
      return {
        isDefault: selected?.isDefault,
        modelId: selected?.modelId,
        reasoningEffort: selected?.reasoningEffort,
      };
    })
    .toEqual({ isDefault: true, modelId: "gpt-5", reasoningEffort: "high" });
});

test("a connected provider and custom OpenAI-compatible server can rotate their API keys inline", async ({
  page,
}) => {
  await registerUser(page, "prk", "Key Rotate User");
  await page.goto("/settings/providers");

  const custom = page.getByRole("listitem", { name: "OpenAI-compatible" });
  await expect(custom.locator("svg").first()).toBeVisible();
  await custom.getByRole("button", { name: "Set up" }).click();
  await custom.getByLabel("Name").fill("Local vLLM");
  await custom.getByLabel("Base URL").fill("http://localhost:8080/v1");
  await custom.getByLabel("API key (optional)").fill("sk-old-1111");
  await custom.getByRole("button", { name: "Add provider" }).click();

  const connected = page.getByRole("listitem", { name: "Local vLLM" });
  await expect(connected).toContainText("Configured");
  await expect(connected).not.toContainText("http://localhost:8080/v1");
  await expect(connected).not.toContainText("…1111");

  await connected.getByRole("button", { name: "Edit" }).click();
  await connected.getByLabel("API key (optional)").fill("sk-new-9999");
  await connected.getByRole("button", { name: "Save changes" }).click();
  await expect
    .poll(async () => {
      const list = (await (await page.request.get("/api/providers")).json()) as {
        name: string;
        keyHint?: string | null;
      }[];
      return list.find((item) => item.name === "Local vLLM")?.keyHint;
    })
    .toBe("9999");
});
