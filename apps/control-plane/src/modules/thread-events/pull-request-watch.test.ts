import { describe, expect, test } from "bun:test";

import { createPullRequestWatch } from "./pull-request-watch";
import { createWaitingEvents } from "./waiting";
import type {
  EventOfferOptions,
  OfferResult,
  PullWatchSource,
  ThreadEvent,
  WatchedPull,
} from "./types";
import type { GithubPullDetail } from "@aven/github/types";
import type { BotThreadDetail } from "@aven/protocol/types";

const watched = (number: number): WatchedPull => ({
  threadId: "t-1",
  userId: "u1",
  threadTitle: "Login",
  repository: "acme/web",
  installationId: "i1",
  number,
  url: `https://github.com/acme/web/pull/${number}`,
  branch: "aven/t-1",
  title: "Add login",
});

const detail = (changes: Partial<GithubPullDetail>): GithubPullDetail =>
  ({
    title: "Add login",
    status: "open",
    checks: { state: "none", runs: [] },
    ...changes,
  }) as GithubPullDetail;

function setup(
  details: Record<number, GithubPullDetail | null | Error>,
  result: OfferResult = "sent",
) {
  const offered: ThreadEvent[] = [];
  const saved: string[] = [];
  const source: PullWatchSource = {
    openPulls: async () => Object.keys(details).map((number) => watched(Number(number))),
    inspect: async (pull) => {
      const found = details[pull.number];

      if (found instanceof Error) throw found;

      return found ?? null;
    },
    saveEnded: async (pull, state) => void saved.push(`${pull.number} ${state}`),
  };
  const watch = createPullRequestWatch({
    source,
    notes: { offer: async (_userId, event) => (offered.push(event), result) },
  });
  return { watch, offered, saved };
}

describe("the pull request watch", () => {
  test("tells about a merge and remembers it, tells about failing checks by name", async () => {
    const { watch, offered, saved } = setup({
      1: detail({ status: "merged" }),
      2: detail({
        headSha: "sha-123",
        checks: {
          state: "failure",
          runs: [
            { name: "lint", state: "success", url: null },
            { name: "unit", state: "failure", url: null },
          ],
        },
      }),
      3: detail({ checks: { state: "pending", runs: [] } }),
    });
    await watch.tick();
    expect(offered.map((event) => event.kind)).toEqual(["merged", "ci_failing"]);
    expect(offered[1]).toMatchObject({
      failing: ["unit"],
      headSha: "sha-123",
      pull: { number: 2 },
    });
    expect(saved).toEqual(["1 merged"]);
  });

  test("a merge that was held back by the rate limit is found again on the next tick", async () => {
    const { watch, saved } = setup({ 1: detail({ status: "merged" }) }, "limited");
    await watch.tick();
    expect(saved).toEqual([]);
  });

  test("a merge whose note failed to send is found again on the next tick", async () => {
    const { watch, saved } = setup({ 1: detail({ status: "merged" }) }, "failed");
    await watch.tick();
    expect(saved).toEqual([]);
  });

  test("a closed pull request is remembered without a note, and one that fails to load does not stop the rest", async () => {
    const { watch, offered, saved } = setup({
      1: new Error("GitHub is down"),
      2: detail({ status: "closed" }),
      3: null,
      4: detail({ status: "merged" }),
    });
    await watch.tick();
    expect(saved).toEqual(["2 closed", "4 merged"]);
    expect(offered.map((event) => event.kind)).toEqual(["merged"]);
  });
});

describe("waiting events", () => {
  const look = (changes: Partial<BotThreadDetail>) =>
    (async () => ({
      id: "t-1",
      title: "Login",
      repository: "acme/web",
      mine: true,
      running: false,
      awaitingAnswer: true,
      question: "Which database?",
      ...changes,
    })) as () => Promise<BotThreadDetail>;

  async function run(
    row: { createdBy: string; state: string } | null,
    changes: Partial<BotThreadDetail> = {},
    options: { isViewing?: (threadId: string, userId: string) => boolean; delayMs?: number } = {},
  ) {
    const offered: { event: ThreadEvent; options?: EventOfferOptions }[] = [];
    const events = createWaitingEvents({
      thread: async () => row,
      look: look(changes),
      notes: {
        offer: async (_userId, event, offerOptions) => (
          offered.push({ event, options: offerOptions }),
          "sent"
        ),
      },
      isViewing: options.isViewing,
      delayMs: options.delayMs ?? 0,
    });
    await events.waiting("t-1", 7);
    return { offered, events };
  }

  test("tells the owner that a thread waits when not viewing it, with a stale-state guard", async () => {
    let awaiting = true;
    const offered: { event: ThreadEvent; options?: EventOfferOptions }[] = [];
    const events = createWaitingEvents({
      thread: async () => ({ createdBy: "u1", state: "open" }),
      look: async () =>
        ({
          id: "t-1",
          title: "Login",
          repository: "acme/web",
          mine: true,
          running: false,
          awaitingAnswer: awaiting,
          question: "Which database?",
        }) as BotThreadDetail,
      notes: {
        offer: async (_userId, event, offerOptions) => (
          offered.push({ event, options: offerOptions }),
          "sent"
        ),
      },
      delayMs: 0,
    });
    await events.waiting("t-1", 7);

    expect(offered).toHaveLength(1);
    expect(offered[0]!.event).toEqual({
      kind: "waiting",
      thread: { id: "t-1", title: "Login", repository: "acme/web" },
      run: 7,
      question: "Which database?",
    });
    expect(await offered[0]!.options?.stillRelevant?.()).toBe(true);
    awaiting = false;
    expect(await offered[0]!.options?.stillRelevant?.()).toBe(false);
  });

  test("says nothing for an archived, snoozed, viewed, answered, running or gone thread", async () => {
    expect((await run({ createdBy: "u1", state: "archived" })).offered).toEqual([]);
    expect((await run({ createdBy: "u1", state: "snoozed" })).offered).toEqual([]);
    expect(
      (await run({ createdBy: "u1", state: "open" }, { awaitingAnswer: false })).offered,
    ).toEqual([]);
    expect((await run({ createdBy: "u1", state: "open" }, { running: true })).offered).toEqual([]);
    expect(
      (
        await run(
          { createdBy: "u1", state: "open" },
          {},
          { isViewing: (threadId, userId) => threadId === "t-1" && userId === "u1" },
        )
      ).offered,
    ).toEqual([]);
    expect((await run(null)).offered).toEqual([]);
  });

  test("waits for the dwell delay and skips if the owner answers or opens the thread in time", async () => {
    let viewing = false;
    let awaiting = true;
    const offered: ThreadEvent[] = [];
    const events = createWaitingEvents({
      thread: async () => ({ createdBy: "u1", state: "open" }),
      look: async () =>
        ({
          id: "t-1",
          title: "Login",
          repository: "acme/web",
          mine: true,
          running: false,
          awaitingAnswer: awaiting,
          question: "Which database?",
        }) as BotThreadDetail,
      notes: { offer: async (_userId, event) => (offered.push(event), "sent") },
      isViewing: () => viewing,
      delayMs: 30,
    });

    await events.waiting("t-1", 1);
    expect(offered).toEqual([]);

    viewing = true;
    await Bun.sleep(50);
    expect(offered).toEqual([]);

    viewing = false;
    await events.waiting("t-1", 2);
    awaiting = false;
    await Bun.sleep(50);
    expect(offered).toEqual([]);

    awaiting = true;
    await events.waiting("t-1", 3);
    await Bun.sleep(50);
    expect(offered).toHaveLength(1);
    expect(offered[0]).toMatchObject({ kind: "waiting", run: 3 });

    await events.waiting("t-1", 4);
    events.close();
    await Bun.sleep(50);
    expect(offered).toHaveLength(1);
  });
});
