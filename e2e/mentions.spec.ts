import type { ChildProcess } from "node:child_process";

import { expect, test } from "@playwright/test";

import { registerUser, threadOnFakeRunner } from "./helpers";

test.describe("mentions in the composer", () => {
  let runner: ChildProcess | undefined;
  test.afterEach(() => {
    runner?.kill();
    runner = undefined;
  });

  test("@ picks a file and / a skill, and the runner is told which", async ({ page }) => {
    await registerUser(page, "men", "Mention User");
    const provider = await page.request.post("/api/providers", {
      data: { kind: "anthropic", name: "Anthropic", apiKey: "sk-ant-test" },
    });
    expect(provider.ok()).toBe(true);
    const { child, events, threadId } = await threadOnFakeRunner(page);
    runner = child;

    await page.goto(`/threads/${threadId}`);
    const prompt = page.getByRole("textbox", { name: "Prompt" });
    const menu = page.getByRole("listbox", { name: "Mention" });

    await prompt.click();
    await page.keyboard.type("fix @greet");
    await expect(menu.getByRole("option", { name: "src/greeting.ts" })).toBeVisible();
    await page.keyboard.press("Enter");
    await page.keyboard.type("with /writ");
    await expect(menu.getByRole("option", { name: /writing-skills/ })).toBeVisible();
    await page.keyboard.press("Enter");
    await expect(menu).toHaveCount(0);
    await expect(prompt.locator('[data-mention="file"]')).toHaveText("src/greeting.ts");
    await expect(prompt.locator('[data-mention="skill"]')).toHaveText("writing-skills");

    await page.keyboard.type("/nothing");
    await expect(menu.getByText("No command or skill matches")).toBeVisible();
    await page.keyboard.press("Enter");

    await expect.poll(() => events.find((event) => event.type === "started")).toBeTruthy();
    const started = events.find((event) => event.type === "started");
    expect(started).toEqual({
      type: "started",
      prompt: "fix @src/greeting.ts with /writing-skills /nothing",
      mentions: [
        { type: "file", name: "src/greeting.ts", from: 4, to: 20 },
        { type: "skill", name: "writing-skills", from: 26, to: 41 },
      ],
    });

    const sent = page.locator('[data-role="user"]');
    await expect(sent.locator('[data-mention="file"]')).toHaveText("src/greeting.ts");
    await expect(sent.locator('[data-mention="skill"]')).toHaveText("writing-skills");
    await expect(sent.locator('[data-mention="skill"] svg')).toHaveCount(0);
    await expect(sent.locator('[data-mention="file"] :is(svg, img)')).toHaveCount(1);
    const height = (await sent.boundingBox())?.height ?? 0;
    expect(height).toBeGreaterThan(0);
    expect(height).toBeLessThan(96);
    await expect(prompt).toHaveText("");
  });

  test("@ picks a folder, and the runner is told it is one", async ({ page }) => {
    await registerUser(page, "men", "Mention User");
    const provider = await page.request.post("/api/providers", {
      data: { kind: "anthropic", name: "Anthropic", apiKey: "sk-ant-test" },
    });
    expect(provider.ok()).toBe(true);
    const { child, events, threadId } = await threadOnFakeRunner(page);
    runner = child;

    await page.goto(`/threads/${threadId}`);
    const prompt = page.getByRole("textbox", { name: "Prompt" });
    const menu = page.getByRole("listbox", { name: "Mention" });

    await prompt.click();
    await page.keyboard.type("look in @sr");
    await expect(menu.getByRole("option", { name: "src/", exact: true })).toBeVisible();
    await page.keyboard.press("Enter");
    await expect(prompt.locator('[data-mention="file"]')).toHaveText("src/");
    await page.keyboard.press("Enter");

    await expect.poll(() => events.find((event) => event.type === "started")).toBeTruthy();
    expect(events.find((event) => event.type === "started")).toMatchObject({
      mentions: [{ type: "file", name: "src/", from: 8, to: 13 }],
    });
    await expect(page.locator('[data-role="user"] [data-mention="file"]')).toHaveAttribute(
      "title",
      "Folder src/",
    );
  });

  test("/ offers the built-in setup skills", async ({ page }) => {
    await registerUser(page, "men", "Mention User");
    const { child, threadId } = await threadOnFakeRunner(page);
    runner = child;
    await page.goto(`/threads/${threadId}`);

    await page.getByRole("textbox", { name: "Prompt" }).click();
    await page.keyboard.type("/setup");

    const menu = page.getByRole("listbox", { name: "Mention" });
    for (const skill of ["setup-ship", "setup-actions", "setup-env"]) {
      await expect(
        menu.getByRole("option").filter({ has: page.getByText(skill, { exact: true }) }),
      ).toBeVisible();
    }
  });

  test("moving through the menu keeps the chosen row in full view", async ({ page }) => {
    await registerUser(page, "men", "Mention User");
    const { child, threadId } = await threadOnFakeRunner(page);
    runner = child;
    await page.setViewportSize({ width: 1400, height: 700 });
    await page.goto(`/threads/${threadId}`);

    await page.getByRole("textbox", { name: "Prompt" }).click();
    await page.keyboard.type("/");
    const menu = page.getByRole("listbox", { name: "Mention" });
    const options = menu.getByRole("option");
    await expect(options.first()).toBeVisible();
    const count = await options.count();
    const chosenInView = () =>
      menu.evaluate((element) => {
        const row = element.querySelector('[data-state="selected"]');
        const list = row?.parentElement;

        if (!row || !list) return false;

        const shown = list.getBoundingClientRect();
        const box = row.getBoundingClientRect();
        return box.top >= shown.top && box.bottom <= shown.bottom;
      });

    for (let step = 0; step <= count; step += 1) {
      await expect.poll(chosenInView).toBe(true);
      await page.keyboard.press("ArrowDown");
    }

    await page.keyboard.press("ArrowUp");
    await expect.poll(chosenInView).toBe(true);
  });
});
