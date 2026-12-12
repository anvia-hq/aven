import { expect, test } from "@playwright/test";
import type { ChildProcess } from "node:child_process";

import { registerUser, threadOnFakeRunner } from "./helpers";

test.describe("adding a folder", () => {
  let runner: ChildProcess | undefined;
  test.afterEach(() => {
    runner?.kill();
    runner = undefined;
  });

  test("picks a folder by browsing the computer, and makes a new one", async ({ page }) => {
    await registerUser(page, "folder", "Folder Person");
    const started = await threadOnFakeRunner(page, { FAKE_DIRS: "/work/code" });
    runner = started.child;

    await page.goto("/projects");
    await page.getByRole("button", { name: "Add project" }).click();
    const dialog = page.getByRole("dialog", { name: "Add a project" });
    await dialog.getByRole("tab", { name: "Folder" }).click();
    await expect(dialog.getByRole("button", { name: "Add", exact: true })).toBeDisabled();

    await dialog.getByRole("button", { name: "code" }).dblclick();
    await expect(dialog.getByText("/work/code", { exact: true })).toBeVisible();
    await expect(dialog.getByRole("button", { name: "notes" })).toBeVisible();

    await dialog.getByRole("button", { name: "New folder" }).click();
    await dialog.getByLabel("Name of the new folder").fill("fresh");
    await dialog.getByRole("button", { name: "Create" }).click();
    await expect(dialog.getByText("/work/code/fresh", { exact: true })).toBeVisible();

    await dialog.getByRole("button", { name: "Up one folder" }).click();
    await dialog.getByRole("button", { name: "notes" }).click();
    await dialog.getByRole("button", { name: "Add", exact: true }).click();

    await expect(page.getByText("Folder added")).toBeVisible();
    await expect(page.getByRole("main").getByRole("link", { name: /^notes/ })).toBeVisible();
  });

  test("clones a repository onto the computer and makes it a project", async ({ page }) => {
    await registerUser(page, "repo", "Repo Person");
    const started = await threadOnFakeRunner(page, { FAKE_DIRS: "/work/code" });
    runner = started.child;

    await page.goto("/projects");
    await page.getByRole("button", { name: "Add project" }).click();
    const dialog = page.getByRole("dialog", { name: "Add a project" });
    await dialog.getByRole("tab", { name: "Clone" }).click();
    const clone = dialog.getByRole("button", { name: "Clone and add" });
    await expect(clone).toBeDisabled();

    await dialog.getByLabel("Repository").fill("acme/storefront");
    await clone.click();

    await expect(page.getByText("Repository added")).toBeVisible();
    await expect(page.getByRole("main").getByRole("link", { name: /^storefront/ })).toBeVisible();
  });

  test("a folder project's page lists its files, shows its README and its commits", async ({
    page,
  }) => {
    const relativeImages: string[] = [];
    await page.route("https://images.example.test/**", (route) =>
      route.fulfill({
        contentType: "image/svg+xml",
        body: "<svg xmlns='http://www.w3.org/2000/svg'/>",
      }),
    );
    page.on("request", (request) => {
      if (request.url().includes("notes-dark.svg")) relativeImages.push(request.url());
    });
    await page.emulateMedia({ colorScheme: "dark" });
    await registerUser(page, "folderpage", "Folder Page");
    const started = await threadOnFakeRunner(page, { FAKE_DIRS: "/work/code" });
    runner = started.child;

    await page.goto("/projects");
    await page.getByRole("button", { name: "Add project" }).click();
    const dialog = page.getByRole("dialog", { name: "Add a project" });
    await dialog.getByRole("tab", { name: "Folder" }).click();
    await dialog.getByRole("button", { name: "code" }).dblclick();
    await dialog.getByRole("button", { name: "notes" }).click();
    await dialog.getByRole("button", { name: "Add", exact: true }).click();
    await page
      .getByRole("main")
      .getByRole("link", { name: /^notes/ })
      .first()
      .click();

    const files = page.getByRole("region", { name: "Files" });
    await expect(files.getByText("package.json")).toBeVisible();
    await expect(files.getByRole("link", { name: "src" })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Notes folder" })).toBeVisible();
    await expect(page.getByText("Kept on the computer.")).toBeVisible();
    await expect(page.getByRole("link", { name: "Docs" })).toHaveCount(0);

    const readme = page.getByRole("region", { name: "README" });
    const logo = readme.getByRole("img", { name: "Notes logo" });
    await expect(logo).toHaveAttribute("src", "https://images.example.test/notes.svg");
    await expect(logo).not.toHaveAttribute("onerror", /.*/);
    await expect(readme.getByText("How it is kept")).toBeVisible();
    await expect(readme.getByRole("img", { name: "Notes picture" })).toBeAttached();
    await expect(readme.locator("source")).toHaveCount(0);
    expect(await page.evaluate(() => "readmeScript" in window)).toBe(false);
    expect(relativeImages).toEqual([]);

    await page.getByRole("tab", { name: "Activity" }).click();
    const commits = page.getByRole("region", { name: "Commits" });
    await expect(commits.getByText("Write the notes")).toBeVisible();
    await expect(commits.getByText("Start the notes folder")).toBeVisible();
    await expect(commits.getByText("v1")).toBeVisible();
    await expect(commits.getByRole("link")).toHaveCount(0);

    await page.getByRole("tab", { name: "Code" }).click();
    await files.getByRole("link", { name: "src" }).click();
    await expect(files.getByText("index.ts")).toBeVisible();
  });
});
