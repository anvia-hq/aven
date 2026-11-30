import { describe, expect, test } from "bun:test";

import { createPullRequestSync } from "./pull-request";
import type { ThreadPullRequest } from "./types";

const thread = { id: "abcdef12-0000-4000-8000-000000000000", organizationId: "org-1" };
const project = { githubInstallationId: "inst-1", repoFullName: "acme/app", defaultBranch: "main" };

const pull = (number: number, extra: Partial<ThreadPullRequest> = {}): ThreadPullRequest => ({
  number,
  url: `https://github.com/acme/app/pull/${number}`,
  branch: "aven/abcdef12",
  title: `Pull ${number}`,
  state: "open",
  ...extra,
});

function setup(
  options: {
    found?: ThreadPullRequest[];
    known?: boolean;
    currentBranch?: string | null;
    byBranch?: ThreadPullRequest[] | null;
  } = {},
) {
  const { found = [], known = true, currentBranch = null, byBranch = [] } = options;
  const asked: unknown[][] = [];
  const askedByBranch: unknown[][] = [];
  const saved: unknown[] = [];
  const sync = createPullRequestSync({
    thread: async () => (known ? { projectId: "p1" } : null),
    project: async () => project,
    find: async (...args) => {
      asked.push(args);
      return found;
    },
    branch: async () => currentBranch,
    findByBranch: async (...args) => {
      askedByBranch.push(args);
      return byBranch;
    },
    save: async (id, pullRequests) => {
      saved.push({ id, pullRequests });
    },
  });
  return { sync, asked, askedByBranch, saved };
}

describe("learning of the pull requests the agent opened", () => {
  test("asks GitHub for the pull requests of the thread's branches and keeps them all", async () => {
    const found = [pull(8, { branch: "aven/abcdef12-docs" }), pull(7)];
    const { sync, asked, askedByBranch, saved } = setup({ found });

    expect(await sync(thread)).toEqual(found);

    expect(asked).toEqual([["inst-1", "acme/app", "aven/abcdef12"]]);
    expect(askedByBranch).toEqual([]);
    expect(saved).toEqual([{ id: thread.id, pullRequests: found }]);
  });

  test("also discovers pull requests for an external branch checked out in the workspace", async () => {
    const external = pull(9, { branch: "chore/remove-unused-exports" });
    const { sync, askedByBranch, saved } = setup({
      found: [],
      currentBranch: "chore/remove-unused-exports",
      byBranch: [external],
    });

    expect(await sync(thread)).toEqual([external]);
    expect(askedByBranch).toEqual([["inst-1", "acme/app", "chore/remove-unused-exports"]]);
    expect(saved).toEqual([{ id: thread.id, pullRequests: [external] }]);
  });

  test("skips branch lookup for the default branch and the thread's own branch prefix", async () => {
    for (const currentBranch of ["main", "aven/abcdef12", "aven/abcdef12-fix"]) {
      const { sync, askedByBranch } = setup({ currentBranch, byBranch: [pull(99)] });
      await sync(thread);
      expect(askedByBranch).toEqual([]);
    }
  });

  test("asks again after every run, since a thread ships again and a pull request gets merged", async () => {
    const { sync, asked } = setup({ found: [pull(7)] });

    await sync(thread);
    await sync(thread);

    expect(asked).toHaveLength(2);
  });

  test("finds nothing when there is none yet, or the thread is gone", async () => {
    const none = setup({ found: [] });
    expect(await none.sync(thread)).toEqual([]);

    const gone = setup({ known: false });
    expect(await gone.sync(thread)).toEqual([]);
    expect(gone.asked).toEqual([]);
    expect(gone.saved).toEqual([]);
  });
});
