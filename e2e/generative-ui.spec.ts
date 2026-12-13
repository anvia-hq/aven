import type { ChildProcess } from "node:child_process";

import { expect, test } from "@playwright/test";

import { registerUser, threadOnFakeRunner } from "./helpers";

test.describe("generative UI in a thread", () => {
  let runner: ChildProcess | undefined;

  test.afterEach(() => {
    runner?.kill("SIGTERM");
    runner = undefined;
  });

  test("renders composed interactive UI, live formula bindings, sandboxed html_preview, send_message, prompt_form submit, and retired HTML notice", async ({
    page,
  }) => {
    await registerUser(page, "genui", "GenUI User");
    const { child, threadId } = await threadOnFakeRunner(page);
    runner = child;

    const postedMessages: string[] = [];
    const submittedForms: Record<string, unknown>[] = [];

    await page.route("**/api/threads", async (route) => {
      if (route.request().method() === "GET") {
        const response = await route.fetch();
        const rows = (await response.json()) as Array<Record<string, unknown>>;
        const patched = rows.map((item) =>
          item.id === threadId ? { ...item, awaitingAnswer: true } : item,
        );
        await route.fulfill({
          response,
          contentType: "application/json",
          body: JSON.stringify(patched),
        });
        return;
      }

      await route.continue();
    });

    await page.route(`**/api/threads/${threadId}/messages`, async (route) => {
      if (route.request().method() === "POST") {
        const body = route.request().postDataJSON() as { prompt?: string };

        if (body.prompt) postedMessages.push(body.prompt);

        await route.fulfill({
          status: 202,
          contentType: "application/json",
          body: JSON.stringify({ steered: false }),
        });
        return;
      }

      await route.continue();
    });

    await page.route(`**/api/threads/${threadId}/respond-ui`, async (route) => {
      const body = route.request().postDataJSON() as { values?: Record<string, unknown> };

      if (body.values) submittedForms.push(body.values);

      await route.fulfill({
        status: 202,
        contentType: "application/json",
        body: JSON.stringify({ ok: true }),
      });
    });

    await page.route(`**/api/threads/${threadId}/events`, async (route) => {
      const snapshot = {
        type: "snapshot",
        running: false,
        messages: [
          { id: "m-0", role: "user", parts: [{ type: "text", text: "Show interactive estimate" }] },
          {
            id: "m-1",
            role: "assistant",
            parts: [
              {
                type: "tool",
                tool: {
                  id: "ui-compose-1",
                  name: "compose_ui",
                  target: "Pricing Estimator",
                  status: "done",
                  output: "Rendered to the user.",
                  ui: {
                    tool: "compose_ui",
                    input: {
                      rootId: "root",
                      data: { seats: "5", price: 20 },
                      nodes: [
                        {
                          id: "root",
                          kind: "card",
                          title: "Pricing Estimator",
                          childIds: ["seats", "total", "preview", "apply"],
                        },
                        {
                          id: "seats",
                          kind: "input",
                          name: "seats",
                          label: "Team seats",
                          inputType: "number",
                          bindPath: "/seats",
                        },
                        {
                          id: "total",
                          kind: "computed_metric",
                          props: {
                            label: "Monthly total",
                            formula: "seats * price",
                            vars: {
                              seats: { $path: "/seats" },
                              price: { $path: "/price" },
                            },
                            format: "currency",
                          },
                        },
                        {
                          id: "preview",
                          kind: "html_preview",
                          props: {
                            title: "Navbar Prototype",
                            html: '<div style="padding:12px;display:flex;justify-content:space-between;align-items:center"><span>Live Proto</span><button id="proto-apply" onclick="window.aven.sendMessage(\'Apply proto\')">Use proto</button></div>',
                          },
                        },
                        {
                          id: "apply",
                          kind: "button",
                          label: "Apply estimate",
                          variant: "primary",
                          action: { type: "send_message", prompt: "Apply the 5-seat estimate" },
                        },
                      ],
                    },
                  },
                },
              },
              {
                type: "tool",
                tool: {
                  id: "ui-form-1",
                  name: "prompt_form",
                  target: "Release settings",
                  status: "running",
                  ui: {
                    tool: "prompt_form",
                    interactive: true,
                    input: {
                      rootId: "form-root",
                      data: { tag: "v1.0.0" },
                      nodes: [
                        {
                          id: "form-root",
                          kind: "card",
                          title: "Release settings",
                          childIds: ["tag", "confirm"],
                        },
                        {
                          id: "tag",
                          kind: "input",
                          name: "tag",
                          label: "Release tag",
                          bindPath: "/tag",
                          checks: [{ rule: "required" }],
                        },
                        {
                          id: "confirm",
                          kind: "button",
                          label: "Confirm release",
                          variant: "primary",
                          action: { type: "submit_form" },
                        },
                      ],
                    },
                  },
                },
              },
              {
                type: "tool",
                tool: {
                  id: "legacy-html",
                  name: "show_artifact",
                  target: "old.html",
                  status: "done",
                  artifacts: [
                    {
                      name: "00000000-0000-4000-8000-000000000099.html",
                      mediaType: "text/html",
                      caption: "Legacy widget",
                    },
                  ],
                },
              },
            ],
          },
        ],
      };

      await route.fulfill({
        status: 200,
        headers: { "content-type": "text/event-stream", "cache-control": "no-cache" },
        body: `data: ${JSON.stringify(snapshot)}\n\n`,
      });
    });

    await page.goto(`/threads/${threadId}`);

    const card = page.locator('[data-role="generative-ui"][data-tool="compose_ui"]');
    await expect(card).toBeVisible();
    await expect(card.getByText("$100")).toBeVisible();

    await card.getByLabel("Team seats").fill("12");
    await expect(card.getByText("$240")).toBeVisible();

    const previewFrame = card.locator('[data-ui-component="html-preview"] iframe');
    await expect(previewFrame).toHaveAttribute("sandbox", "allow-scripts");
    await expect(previewFrame.contentFrame().getByText("Live Proto")).toBeVisible();

    const form = page.locator('[data-role="generative-ui"][data-tool="prompt_form"]');
    await expect(form).toBeVisible();
    await form.getByLabel("Release tag").fill("v2.1.0");
    await form.getByRole("button", { name: "Confirm release" }).click();
    await expect.poll(() => submittedForms).toEqual([{ tag: "v2.1.0" }]);

    await card.getByRole("button", { name: "Apply estimate" }).click();
    await expect.poll(() => postedMessages).toEqual(["Apply the 5-seat estimate"]);

    await previewFrame.contentFrame().getByRole("button", { name: "Use proto" }).click();
    await expect.poll(() => postedMessages).toEqual(["Apply the 5-seat estimate", "Apply proto"]);

    await expect(page.locator('[data-role="retired-artifact-page"]')).toContainText(
      "Interactive HTML pages were replaced by Generative UI.",
    );
    await expect(page.locator('[data-role="retired-artifact-page"] iframe')).toHaveCount(0);
  });
});
