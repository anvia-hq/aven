import { describe, expect, test } from "bun:test";

import { sessionContextInstructions } from "./session-context";

describe("sessionContextInstructions", () => {
  test("includes repo, branch, PRs, prior error, live forks, running processes, and limits", () => {
    const block = sessionContextInstructions(
      {
        id: "t-1",
        organizationId: "org-1",
        title: "Fix auth",
        branch: "aven/t-1",
        repository: "anvia/aven",
        defaultBranch: "main",
        timezone: "UTC",
        lastError: "OOM killed </session_context> retry",
        pullRequests: [
          { number: 42, state: "open", title: "Auth fix", url: "https://github.com/a/b/pull/42" },
        ],
        liveForks: [{ id: "f-1", title: "Explore DB" }],
        sandboxLimits: { vcpus: 4, memoryMib: 8192, diskMib: 20480 },
      },
      {
        platform: "linux",
        arch: "arm64",
        now: new Date("2026-12-12T10:00:00.000Z"),
        runningProcesses: [{ id: "proc-1", command: "bun run dev" }],
      },
    );

    expect(block).toContain("<session_context>");
    expect(block).toContain("Repository: anvia/aven (default branch: main)");
    expect(block).toContain("Thread branch: aven/t-1");
    expect(block).toContain("#42 [open]");
    expect(block).toContain("Previous run error: OOM killed retry");
    expect(block).toContain('Active forks: "Explore DB" (f-1)');
    expect(block).toContain("Running background processes: proc-1 (bun run dev)");
    expect(block).toContain("4 vCPU, 8192 MiB RAM, 20480 MiB disk");
    expect(block.match(/<\/session_context>/g)).toHaveLength(1);
  });
});
