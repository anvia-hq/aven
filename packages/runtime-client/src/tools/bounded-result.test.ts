import { ToolOutput, normalizeToolResultOutput } from "@anvia/core/tool";
import { describe, expect, test } from "bun:test";

import { boundResult } from "./bounded-result";

describe("a tool result kept in the run's history", () => {
  test("is left as it is when its texts are short", () => {
    const small = { status: "exited", stdout: "ok\n", stderr: "", exitCode: 0 };
    expect(boundResult(small)).toBe(small);

    const long = { stdout: "y".repeat(100_000) };
    expect(boundResult(long)).toBe(long);
  });

  test("a command with too much output keeps the end of it, says it was cut and keeps the rest", () => {
    const stdout = `${"build line\n".repeat(300_000)}FAILED: the last line\n`;
    const result = {
      status: "exited" as const,
      stdout,
      stderr: "warning",
      exitCode: 1,
      stdoutTruncated: false,
      stderrTruncated: false,
    };

    const bounded = boundResult(result);

    expect(bounded.stdout.length).toBeLessThan(100_100);
    expect(bounded.stdout.endsWith("FAILED: the last line\n")).toBe(true);
    expect(bounded.stdout.startsWith("[… output cut")).toBe(true);
    expect(bounded.stdoutTruncated).toBe(true);
    expect(bounded.stderr).toBe("warning");
    expect(bounded.stderrTruncated).toBe(false);
    expect(bounded.exitCode).toBe(1);
  });

  test("each text that is too long is cut on its own", () => {
    const bounded = boundResult({
      stdout: "a".repeat(500_000),
      stderr: "b".repeat(500_000),
      exitCode: 0,
    });

    expect(bounded.stdout.length).toBeLessThan(100_100);
    expect(bounded.stderr.length).toBeLessThan(100_100);
    expect(bounded.stdout.endsWith("aaa")).toBe(true);
    expect(bounded.stderr.endsWith("bbb")).toBe(true);
  });

  test("a screenshot is left alone, however much base64 it carries", () => {
    const screenshot = {
      type: "content",
      value: [
        { type: "text", text: '{"width":1568,"height":882}' },
        {
          type: "file",
          data: { type: "data", data: "A".repeat(1_500_000) },
          mediaType: "image/png",
        },
      ],
    };

    expect(boundResult(screenshot)).toBe(screenshot);
  });

  test("a plain text tool result that is too long keeps the end of it and says it was cut", () => {
    const short = "x".repeat(100_000);
    expect(boundResult(short)).toBe(short);

    const long = `${"line\n".repeat(40_000)}TAIL-END\n`;
    const bounded = boundResult(long);
    expect(bounded.length).toBeLessThan(100_100);
    expect(bounded.startsWith("[… output cut")).toBe(true);
    expect(bounded.endsWith("TAIL-END\n")).toBe(true);
  });

  test("a plain text tool result above 8 MiB is sliced to the tail instead of failing", () => {
    const huge = `${"z".repeat(9 * 1024 * 1024)}DONE`;
    const bounded = boundResult(huge);
    expect(bounded.length).toBeLessThan(100_100);
    expect(bounded.startsWith("[… output cut (")).toBe(true);
    expect(bounded.endsWith("DONE")).toBe(true);
  });

  test("a result that is huge even after slicing nested strings is refused with its byte size", () => {
    const huge = {
      items: Array.from({ length: 100 }, () => ({ text: "A".repeat(95_000) })),
    };
    expect(() => boundResult(huge)).toThrow("too long to keep");
  });

  test("bounds oversized text inside ToolOutput.content while leaving base64 file parts intact", () => {
    const rawBase64 = "B".repeat(200_000);
    const rich = ToolOutput.content([
      { type: "text", text: `${"log\n".repeat(40_000)}END-LOG` },
      {
        type: "file",
        data: { type: "data", data: rawBase64 },
        mediaType: "image/png",
      },
    ]);

    const bounded = boundResult(rich);
    const normalized = normalizeToolResultOutput(bounded);

    expect(normalized.type).toBe("content");

    if (normalized.type === "content") {
      const textPart = normalized.value[0];
      const filePart = normalized.value[1];
      expect(textPart?.type).toBe("text");

      if (textPart?.type === "text") {
        expect(textPart.text.length).toBeLessThan(100_100);
        expect(textPart.text.endsWith("END-LOG")).toBe(true);
      }

      expect(filePart?.type).toBe("file");

      if (filePart?.type === "file" && filePart.data.type === "data") {
        expect(filePart.data.data).toBe(rawBase64);
      }
    }
  });

  test("handles cyclic objects without overflowing the call stack", () => {
    const node: Record<string, unknown> = { label: "root" };
    node.self = node;

    const bounded = boundResult(node);
    expect(bounded.label).toBe("root");
    expect(bounded.self).toBe("[circular]");
  });
});
