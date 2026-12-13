import { describe, expect, test } from "bun:test";
import { z } from "zod";

import {
  composeUiTool,
  isGenerativeUiToolName,
  isInteractiveFormToolName,
  promptFormTool,
  uiToolTarget,
} from "./catalog";
import { AVEN_STANDALONE_UI_TOOLS, computedMetric } from "./components";
import { evaluateFormula, formatFormulaValue, interpolatePromptTemplate } from "./formula";
import { HTML_PREVIEW_CSP, prepareHtmlPreviewDocument } from "./html-document";

describe("generative-ui catalog", () => {
  test("every standalone, compose_ui, and prompt_form schema serializes to JSON Schema cleanly", () => {
    const tools = [...AVEN_STANDALONE_UI_TOOLS, composeUiTool, promptFormTool];

    for (const tool of tools) {
      const jsonSchema = z.toJSONSchema(tool.inputSchema, { unrepresentable: "any" });
      expect(jsonSchema).toBeDefined();
      expect(typeof jsonSchema).toBe("object");
      expect(isGenerativeUiToolName(tool.name)).toBe(true);
    }

    expect(isInteractiveFormToolName("prompt_form")).toBe(true);
    expect(isInteractiveFormToolName("compose_ui")).toBe(false);
  });

  test("compose_ui accepts custom components and $path bindings inside computed_metric", () => {
    const parsed = composeUiTool.inputSchema.safeParse({
      rootId: "root",
      data: { seats: 12, price: 29 },
      nodes: [
        { id: "root", kind: "card", title: "Pricing", childIds: ["seats", "total"] },
        { id: "seats", kind: "input", name: "seats", inputType: "number", bindPath: "/seats" },
        {
          id: "total",
          kind: "computed_metric",
          props: {
            label: "Monthly total",
            formula: "seats * price",
            vars: { seats: { $path: "/seats" }, price: { $path: "/price" } },
            format: "currency",
          },
        },
      ],
    });

    expect(parsed.success).toBe(true);
    expect(uiToolTarget("compose_ui", parsed.success ? parsed.data : {})).toBe("Pricing");

    const resolvedBoolean = computedMetric.inputSchema.safeParse({
      label: "Discounted",
      formula: "if(enabled, 10, 0)",
      vars: { enabled: true, optional: null },
    });
    expect(resolvedBoolean.success).toBe(true);
  });
});

describe("formula evaluator", () => {
  test("evaluates arithmetic, functions, comparisons, and ternaries safely", () => {
    expect(
      evaluateFormula("users * price * (1 - discount / 100)", {
        users: 10,
        price: 50,
        discount: 20,
      }),
    ).toBe(400);
    expect(evaluateFormula("round(avg(10, 20, 35), 1)")).toBe(21.7);
    expect(evaluateFormula("(((1)))")).toBe(1);
    expect(evaluateFormula("round(max(0, (a + b) * (1 - c)), 2)", { a: 10, b: 20, c: 0.25 })).toBe(
      22.5,
    );
    expect(evaluateFormula(`${"(".repeat(40)}1${")".repeat(40)}`)).toBeUndefined();
    expect(evaluateFormula("users >= 10 ? 0.8 : 1", { users: 12 })).toBe(0.8);
    expect(evaluateFormula("clamp(x, 0, 100)", { x: 150 })).toBe(100);
    expect(evaluateFormula("if(enabled, base * 2, base)", { enabled: true, base: 15 })).toBe(30);
    expect(evaluateFormula("1 / 0")).toBeUndefined();
    expect(evaluateFormula("process.exit(1)")).toBeUndefined();
  });

  test("formats values and interpolates prompt templates", () => {
    expect(formatFormulaValue(1250.5, { format: "currency" })).toBe("$1,250.50");
    expect(formatFormulaValue(0.245, { format: "percent", decimals: 1 })).toBe("24.5%");
    expect(
      interpolatePromptTemplate("Deploy {{replicas}} to {{env}}", { replicas: 3, env: "prod" }),
    ).toBe("Deploy 3 to prod");
  });
});

describe("html preview document builder", () => {
  test("wraps fragments with strict CSP, theme variables, dark class, and aven bridge", () => {
    const doc = prepareHtmlPreviewDocument({
      html: '<header class="nav"><button onclick="window.aven.sendMessage(\'Apply A\')">Apply</button></header>',
      token: "tok-123",
      dark: true,
      themeVars: {
        background: "oklch(0.14 0.01 260)",
        foreground: "#f5f5f5",
        primary: "bad; background: url(https://evil.test)",
      },
    });

    expect(doc).toContain("<!doctype html>");
    expect(doc).toContain('<html class="dark">');
    expect(doc).toContain(`content="${HTML_PREVIEW_CSP}"`);
    expect(doc).toContain("--aven-background:oklch(0.14 0.01 260);");
    expect(doc).toContain("--aven-foreground:#f5f5f5;");
    expect(doc).not.toContain("evil.test");
    expect(doc).toContain("window.aven=Object.freeze");
    expect(doc).toContain('"tok-123"');
  });

  test("strips untrusted CSP and base tags from full HTML documents before injecting Aven CSP", () => {
    const doc = prepareHtmlPreviewDocument({
      html: '<!doctype html><html><head><meta http-equiv="Content-Security-Policy" content="default-src *"><base href="https://evil.test/"><title>Proto</title></head><body><p>Hi</p></body></html>',
      token: "tok-456",
    });

    expect(doc).not.toContain("default-src *");
    expect(doc).not.toContain("evil.test");
    expect(doc).toContain(`content="${HTML_PREVIEW_CSP}"`);
    expect(doc).toContain("<title>Proto</title>");
    expect(doc).toContain("<p>Hi</p>");
  });

  test("does not inject CSP inside HTML comments or scripts and strips refresh meta and url() CSS vars", () => {
    const commented = prepareHtmlPreviewDocument({
      html: '<!-- <head> --><html><body><meta http-equiv="refresh" content="0;url=https://evil.test"><p>Safe</p></body></html>',
      token: "tok-adv",
      dark: true,
      themeVars: {
        primary: "url(//evil.test/x)",
      },
    });

    const cspIndex = commented.indexOf(`content="${HTML_PREVIEW_CSP}"`);
    const commentIndex = commented.indexOf("<!-- <head> -->");
    expect(cspIndex).toBeGreaterThan(-1);
    expect(cspIndex).toBeLessThan(commentIndex);
    expect(commented).not.toContain('http-equiv="refresh"');
    expect(commented).not.toContain("url(//evil.test/x)");

    const scripted = prepareHtmlPreviewDocument({
      html: '<script>const s = "<head>";</script><p>Body</p>',
      token: "tok-adv2",
    });
    expect(scripted.indexOf(`content="${HTML_PREVIEW_CSP}"`)).toBeLessThan(
      scripted.indexOf("<script>const s"),
    );

    const existingClass = prepareHtmlPreviewDocument({
      html: '<!doctype html><html class="custom"><head><title>A</title></head><body>Hi</body></html>',
      token: "tok-adv3",
      dark: true,
    });
    expect(existingClass).toContain('<html class="custom dark">');
  });
});
