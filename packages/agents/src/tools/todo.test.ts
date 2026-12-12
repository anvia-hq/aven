import { describe, expect, test } from "bun:test";

import { createTodoTool, createTodoTools } from "./todo";

describe("todo_write", () => {
  test("shows the list as a checklist with how far it is", async () => {
    const output = await createTodoTool().call({
      todos: [
        { content: "Read the code", status: "completed" },
        { content: "Write the fix", status: "in_progress" },
        { content: "Run the tests", status: "pending" },
      ],
    });
    expect(output).toBe(
      "Task list (1/3 done):\n[x] Read the code\n[~] Write the fix\n[ ] Run the tests",
    );
  });

  test("todo_read returns the current list saved by todo_write", async () => {
    const [write, read] = createTodoTools();
    expect(await read.call({})).toBe("Task list is empty.");
    await write.call({
      todos: [
        { content: "Step 1", status: "completed" },
        { content: "Step 2", status: "in_progress" },
      ],
    });
    expect(await read.call({})).toBe("Task list (1/2 done):\n[x] Step 1\n[~] Step 2");
  });

  test("more than one step in progress is refused", async () => {
    await expect(
      createTodoTool().call({
        todos: [
          { content: "a", status: "in_progress" },
          { content: "b", status: "in_progress" },
        ],
      }),
    ).rejects.toThrow("2 steps are in_progress");
  });

  test("an empty list clears it", async () => {
    expect(await createTodoTool().call({ todos: [] })).toBe("Task list cleared.");
  });
});
