import { expect, test } from "@playwright/test";

import { addRunner, connectGithub, importRepository, registerUser } from "./helpers";

test.describe("settings", () => {
  test("user menu opens personal and workspace settings", async ({ page }) => {
    await registerUser(page, "ws", "Workspace User");
    const account = page.getByRole("navigation", { name: "Aven" });

    await account.getByRole("button", { name: /Workspace User/ }).click();
    const menu = page.getByRole("menu");
    await expect(menu).toContainText("Workspace User");
    await expect(menu).toContainText("@");
    await expect(menu.getByRole("menuitem", { name: "Sign out" })).toHaveAttribute(
      "data-variant",
      "destructive",
    );
    expect(
      await menu
        .getByRole("menuitem")
        .evaluateAll((items) => items.map((item) => item.textContent)),
    ).toEqual([
      expect.stringContaining("member"),
      expect.stringContaining("Personal settings"),
      expect.stringContaining("Command palette"),
      expect.stringContaining("Sign out"),
    ]);
    const shapes = await menu.locator("[data-slot='avatar']").evaluateAll((avatars) =>
      avatars.map((avatar) => {
        const box = avatar.getBoundingClientRect();
        return [Math.round(box.width), Math.round(box.height)];
      }),
    );
    expect(shapes).toHaveLength(2);
    for (const [width, height] of shapes) {
      expect(width).toBe(height);
      expect(width).toBeLessThanOrEqual(40);
    }
    expect(await menu.evaluate((element) => element.scrollWidth <= element.clientWidth)).toBe(true);
    await page.getByRole("menuitem", { name: /Personal settings/ }).click();
    await expect(page).toHaveURL(/\/settings\/general$/);
    await expect(page.getByRole("heading", { name: "General" })).toBeVisible();

    await expect(page.getByRole("link", { name: "Aven", exact: true })).toBeVisible();
    await account.getByRole("button", { name: /Workspace User/ }).click();
    const organizationRow = page
      .getByRole("menu")
      .getByRole("menuitem", { name: /Organization settings/ });
    await expect(organizationRow).toHaveAccessibleName(/Organization settings, .+, \d+ members?/);
    await organizationRow.click();
    await expect(page).toHaveURL(/\/settings\/members$/);

    await page.getByRole("link", { name: "Aven", exact: true }).click();
    await expect(page).toHaveURL(/\/threads$/);
  });

  test("settings navigation reaches every page", async ({ page }) => {
    await registerUser(page, "ws", "Workspace User");
    await page.goto("/settings");
    await expect(page).toHaveURL(/\/settings\/general$/);

    const nav = page.getByRole("navigation", { name: "Settings" });
    for (const [name, url] of [
      ["General", /general$/],
      ["Appearance", /appearance$/],
      ["Providers", /providers$/],
      ["Overview", /workspace$/],
      ["Members", /members$/],
      ["Runtimes", /runtimes$/],
      ["Variables", /variables$/],
      ["Profile", /profile$/],
    ] as const) {
      await nav.getByRole("link", { name }).click();
      await expect(page).toHaveURL(url);
    }
  });

  test("a provider with one credential is set up, edited and removed", async ({ page }) => {
    await registerUser(page, "ws", "Workspace User");
    await page.route("**/api/providers/models", (route) =>
      route.fulfill({ json: { models: ["deploy-one", "deploy-two"] } }),
    );
    await page.route("**/api/providers/*/models", (route) =>
      route.fulfill({ json: { models: ["deploy-one", "deploy-two"], efforts: {} } }),
    );
    await page.goto("/settings/providers");
    const azure = page.getByRole("listitem", { name: "Azure OpenAI" });

    await azure.getByRole("button", { name: "Set up" }).click();
    await page.getByLabel("Resource URL").fill("https://my-resource.openai.azure.com/openai");
    await page.getByLabel("API key").fill("azure-secret-1234");
    await expect(page.getByRole("combobox", { name: "Deployment" })).toContainText("deploy-one");
    await page.getByRole("button", { name: "Add provider" }).click();

    await expect(azure).toContainText("deploy-one");
    await expect(azure).toContainText("Configured");
    await expect(azure.getByRole("button", { name: "Set up" })).toHaveCount(0);

    await azure.getByRole("button", { name: "Edit" }).click();
    await page.getByRole("combobox", { name: "Deployment" }).click();
    await page.getByRole("option", { name: "deploy-two" }).click();
    await page.getByRole("button", { name: "Save changes" }).click();
    await expect(page.getByRole("button", { name: "Save changes" })).toHaveCount(0);
    await expect(azure).toContainText("deploy-two");

    await azure.getByRole("button", { name: "Edit" }).click();
    await azure.getByRole("button", { name: "Remove Azure OpenAI" }).click();
    await expect(azure.getByRole("button", { name: "Set up" })).toBeVisible();
    await expect(
      page
        .getByRole("listitem", { name: "OpenAI-compatible" })
        .getByRole("button", { name: "Set up" }),
    ).toBeVisible();
  });

  test("the kinds with an address make it from what the form asks, and each compatible service has its own panel", async ({
    page,
  }) => {
    await registerUser(page, "ws", "Workspace User");
    await page.route("**/api/providers/models", async (route) => {
      const sent = route.request().postDataJSON() as { kind: string; baseUrl?: string };
      const byKind: Record<string, string[]> = {
        bedrock: ["openai.gpt-oss-120b"],
        vertex: ["google/gemini-2.5-flash"],
        gemini: ["gemini-2.5-flash"],
      };
      let models = byKind[sent.kind] ?? ["model-a"];

      if (sent.baseUrl?.includes("groq")) models = ["llama-3.3-70b-versatile"];

      if (sent.baseUrl?.includes("11434")) models = ["llama3.1"];

      return route.fulfill({ json: { models } });
    });
    await page.goto("/settings/providers");
    const connected = page.getByRole("list").first();

    await page
      .getByRole("listitem", { name: "Amazon Bedrock" })
      .getByRole("button", { name: "Set up" })
      .click();
    await page.getByLabel("Region").fill("us-west-2");
    await page.getByLabel("API key").fill("bedrock-secret-4321");
    await expect(page.getByRole("combobox", { name: "Model" })).toContainText(
      "openai.gpt-oss-120b",
    );
    await page.getByRole("button", { name: "Add provider" }).click();
    const bedrock = page.getByRole("listitem", { name: "Amazon Bedrock", exact: true }).first();
    await expect(bedrock).toContainText("openai.gpt-oss-120b");
    await expect(bedrock).toContainText("Configured");

    await page
      .getByRole("listitem", { name: "Google Vertex AI" })
      .getByRole("button", { name: "Set up" })
      .click();
    await page.getByLabel("Project ID").fill("my-project-123");
    await page.getByLabel("Location").fill("global");
    await page.getByLabel("Credential").fill("ya29.pasted-token-9876");
    await expect(page.getByRole("combobox", { name: "Model" })).toContainText(
      "google/gemini-2.5-flash",
    );
    await page.getByRole("button", { name: "Add provider" }).click();
    const vertex = page.getByRole("listitem", { name: "Google Vertex AI", exact: true }).first();
    await expect(vertex).toContainText("google/gemini-2.5-flash");
    await expect(vertex).toContainText("Configured");

    const gemini = page.getByRole("listitem", { name: "Google Gemini" });
    await gemini.getByRole("button", { name: "Set up" }).click();
    await page.getByLabel("API key").fill("AIza-secret-5555");
    await page.getByRole("button", { name: "Add provider" }).click();
    await expect(gemini).toContainText("Configured");
    await expect(gemini.getByRole("button", { name: "Set up" })).toHaveCount(0);
    await expect(connected).toBeVisible();

    const addRows = page
      .getByRole("listitem")
      .filter({ has: page.getByRole("button", { name: /^(Add|Set up)$/ }) });
    await expect(addRows.last()).toHaveAccessibleName("OpenAI-compatible");
    const groq = page.getByRole("listitem", { name: "Groq" });
    await expect(groq).toContainText("Fast open models");
    await groq.getByRole("button", { name: "Set up" }).click();
    await expect(page.getByLabel("Base URL")).toHaveCount(0);
    await expect(page.getByLabel("API key")).toHaveAttribute("required", "");
    await page.getByLabel("API key").fill("gsk-secret-7777");
    await expect(page.getByRole("combobox", { name: "Model" })).toContainText(
      "llama-3.3-70b-versatile",
    );
    await page.getByRole("button", { name: "Add provider" }).click();
    await expect(page.getByRole("listitem", { name: "Groq" })).toContainText(
      "llama-3.3-70b-versatile",
    );
    await expect(page.getByRole("listitem", { name: "Groq" })).toContainText("Configured");
    await expect(
      page.getByRole("listitem", { name: "Groq" }).getByRole("button", { name: "Set up" }),
    ).toHaveCount(0);

    await page
      .getByRole("listitem", { name: "Ollama" })
      .getByRole("button", { name: "Set up" })
      .click();
    await expect(page.getByLabel("API key (optional)")).not.toHaveAttribute("required", "");
    await expect(page.getByRole("combobox", { name: "Model" })).toContainText("llama3.1");
    await page.getByRole("button", { name: "Add provider" }).click();
    await expect(page.getByRole("listitem", { name: "Ollama" })).toContainText("llama3.1");
    await expect(page.getByRole("listitem", { name: "Ollama" })).toContainText("Configured");
    await expect(
      page
        .getByRole("listitem", { name: "OpenAI-compatible" })
        .getByRole("button", { name: "Set up" }),
    ).toBeVisible();
  });

  test("invite and remove a member", async ({ page }) => {
    await registerUser(page, "ws", "Workspace User");
    await page.goto("/settings/members");
    const table = page.getByRole("list", { name: "Members" });
    await expect(table.getByRole("listitem")).toHaveCount(1);

    await page.getByRole("button", { name: "Invite member" }).click();
    await page.getByLabel("Email").fill("new.person@aven.test");
    await page.getByRole("button", { name: "Send invite" }).click();

    await expect(page.getByText("Invitation created")).toBeVisible();
    await expect(
      table.getByRole("listitem").filter({ hasText: "new.person@aven.test" }),
    ).toContainText("Pending");

    await page.getByRole("button", { name: "Remove new.person" }).click();
    await expect(table.getByText("new.person@aven.test")).toHaveCount(0);
  });
});

test.describe("sidebar and search", () => {
  test("the command palette opens with the keyboard and navigates", async ({ page }) => {
    await registerUser(page, "ws", "Workspace User");
    await addRunner(page);
    await connectGithub(page);
    await page.goto("/threads");
    await importRepository(page, "docs-site");

    await expect(page.getByRole("heading", { name: "What should we build?" })).toBeVisible();
    await page.keyboard.press("ControlOrMeta+k");
    await expect(page.getByPlaceholder("Search threads, projects and pages…")).toBeVisible();

    await page.keyboard.type("members");
    await page.keyboard.press("Enter");
    await expect(page).toHaveURL(/\/settings\/members$/);

    await page.keyboard.press("ControlOrMeta+k");
    await page.keyboard.type("docs-site");
    await page.getByRole("option", { name: "docs-site", exact: true }).click();
    await expect(page).toHaveURL(/\/projects\/[0-9a-f-]{36}$/);

    const search = page.getByPlaceholder("Search threads, projects and pages…");
    await page.getByRole("button", { name: "Search", exact: true }).click();
    await expect(search).toHaveValue("");
    await expect(page.getByRole("option", { name: "docs-site", exact: true })).toBeVisible();
  });
});
