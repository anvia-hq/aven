import { expect, test } from "bun:test";

import { isHiddenSystemNote, systemNoteOf } from "./system-notes";

test("a process or fork note is its first line, and an ordinary message is not a note", () => {
  expect(
    systemNoteOf(
      "[process] Process p1 (bun test) ended with exit code 0 after 3s.\nYou started it...\n<process_output>\nok\n</process_output>",
    ),
  ).toEqual({ kind: "process", line: "Process p1 (bun test) ended with exit code 0 after 3s." });
  expect(systemNoteOf('[fork] Your fork "A" (x) is done.')).toEqual({
    kind: "fork",
    line: 'Your fork "A" (x) is done.',
  });
  expect(systemNoteOf('[continued] Continued from "A", now on box\n\nYou continue...')).toEqual({
    kind: "continued",
    line: 'Continued from "A", now on box',
  });
  expect(
    systemNoteOf(
      "[notice] This is an automatic notice from Aven, not from the person: you have used 100 of your 200 turns.",
    ),
  ).toEqual({
    kind: "notice",
    line: "This is an automatic notice from Aven, not from the person: you have used 100 of your 200 turns.",
  });
  expect(
    systemNoteOf(
      "[drain] This sandbox reached its maximum continuous runtime limit and is stopping.",
    ),
  ).toEqual({
    kind: "drain",
    line: "This sandbox reached its maximum continuous runtime limit and is stopping.",
  });
  expect(systemNoteOf("please fix the [process] docs")).toBeNull();
  expect(systemNoteOf("[from main] hi")).toBeNull();
});

test("legacy untagged hand-off and drain prompts are classified as notice and drain", () => {
  expect(
    systemNoteOf(
      "This is an automatic notice from Aven, not from the person: you have used 100 of your 200 turns.\nMore details",
    ),
  ).toEqual({
    kind: "notice",
    line: "This is an automatic notice from Aven, not from the person: you have used 100 of your 200 turns.",
  });
  expect(
    systemNoteOf(
      "This sandbox reached its maximum continuous runtime limit and is stopping. Finish your current step cleanly.",
    ),
  ).toEqual({
    kind: "drain",
    line: "This sandbox reached its maximum continuous runtime limit and is stopping. Finish your current step cleanly.",
  });
  expect(
    systemNoteOf(
      "This workspace reached its cloud sandbox spend limit and the sandbox is stopping. Finish your current step cleanly.",
    ),
  ).toEqual({
    kind: "drain",
    line: "This workspace reached its cloud sandbox spend limit and the sandbox is stopping. Finish your current step cleanly.",
  });
  expect(
    systemNoteOf(
      "This sandbox provider is being drained and the sandbox is stopping. Finish your current step cleanly.",
    ),
  ).toEqual({
    kind: "drain",
    line: "This sandbox provider is being drained and the sandbox is stopping. Finish your current step cleanly.",
  });
});

test("isHiddenSystemNote hides process, fork, notice, and drain while keeping continued and compaction", () => {
  expect(isHiddenSystemNote("process")).toBe(true);
  expect(isHiddenSystemNote("fork")).toBe(true);
  expect(isHiddenSystemNote("notice")).toBe(true);
  expect(isHiddenSystemNote("drain")).toBe(true);
  expect(isHiddenSystemNote("continued")).toBe(false);
  expect(isHiddenSystemNote("compaction")).toBe(false);
});
