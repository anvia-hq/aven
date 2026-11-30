import { describe, expect, test } from "bun:test";

import { connectionOf, shipActionOf } from "./ship-state";
import type { ShipFacts } from "./types";

const pull = { number: 658, url: "u", branch: "b", title: "t", state: "open" as const };

const facts = (over: Partial<ShipFacts> = {}): ShipFacts => ({
  running: false,
  shipping: false,
  gate: { kind: "ready", custom: true },
  connected: true,
  changes: { loaded: true, available: true, problem: null, any: false },
  branch: { loaded: true, available: true, problem: null, any: true },
  branchPulls: { loaded: true, problem: null, known: true, any: false },
  pullRequests: [],
  ...over,
});

describe("Open a PR", () => {
  test("waits for GitHub's answer, and is not offered when GitHub cannot say", () => {
    const waiting = { loaded: false, problem: null, known: false, any: false };
    expect(shipActionOf(facts({ branchPulls: waiting }))).toEqual({ kind: "loading" });
    const refused = { loaded: true, problem: "GitHub is down", known: false, any: false };
    expect(shipActionOf(facts({ branchPulls: refused }))).toEqual({ kind: "none" });
    const unnamed = { loaded: true, problem: null, known: false, any: false };
    expect(shipActionOf(facts({ branchPulls: unnamed }))).toEqual({ kind: "none" });
  });

  test("is not offered when the branch holds nothing beyond the default branch, or the thread has a pull request", () => {
    const branch = { loaded: true, available: true, problem: null, any: false };
    expect(shipActionOf(facts({ branch }))).toEqual({ kind: "none" });
    expect(shipActionOf(facts({ pullRequests: [pull] }))).toEqual({ kind: "none" });
  });

  test("is held back while the agent works", () => {
    expect(shipActionOf(facts({ running: true }))).toEqual({
      kind: "open",
      disabled: true,
      custom: true,
    });
  });

  test("does not wait for a branch read that is not made while the agent works", () => {
    const unread = { loaded: false, available: null, problem: null, any: false };
    expect(shipActionOf(facts({ running: true, branch: unread }))).toEqual({ kind: "none" });
    expect(shipActionOf(facts({ shipping: true, branch: unread }))).toEqual({ kind: "none" });
    expect(shipActionOf(facts({ branch: unread }))).toEqual({ kind: "loading" });
  });
});

describe("whether GitHub is connected", () => {
  const account = { data: { connected: false } };

  test("a project connected through the runner's login needs no account", () => {
    expect(connectionOf({ machine: true, account: null })).toBe(true);
  });

  test("otherwise asks GitHub for the account", () => {
    expect(connectionOf({ machine: false, account: null })).toBe(null);
    expect(connectionOf({ machine: false, account })).toBe(false);
    expect(connectionOf({ machine: false, account: { data: { connected: true } } })).toBe(true);
  });
});

describe("the ship button says what it will do", () => {
  const unshipped = { changes: { loaded: true, available: true, problem: null, any: true } };

  test("updates the open PR by its number", () => {
    expect(shipActionOf(facts({ ...unshipped, pullRequests: [pull] }))).toMatchObject({
      label: "Update PR #658",
      primary: false,
      canOpenNew: true,
    });
  });

  test("opens a new PR once the last one is merged or closed", () => {
    for (const state of ["merged", "closed"] as const) {
      expect(
        shipActionOf(facts({ ...unshipped, pullRequests: [{ ...pull, state }] })),
      ).toMatchObject({ label: "Open new PR", primary: false, canOpenNew: false });
    }
  });

  test("waits before offering Open PR when unshipped changes are on an external branch", () => {
    const waiting = { loaded: false, problem: null, known: false, any: false };
    expect(
      shipActionOf(facts({ ...unshipped, externalBranch: true, branchPulls: waiting })),
    ).toEqual({ kind: "loading" });
    expect(
      shipActionOf(facts({ ...unshipped, externalBranch: true, pullRequests: [pull] })),
    ).toMatchObject({ label: "Update PR #658", primary: false });
    expect(
      shipActionOf(facts({ ...unshipped, externalBranch: false, branchPulls: waiting })),
    ).toMatchObject({ kind: "ship", label: "Open PR", primary: true });
  });
});

describe("a repository without .aven/ship.md", () => {
  const plain = { kind: "ready", custom: false } as const;

  test("can still be shipped, with Aven's default, and says it is not set up", () => {
    const changes = { loaded: true, available: true, problem: null, any: true };
    expect(shipActionOf(facts({ gate: plain, changes }))).toMatchObject({
      kind: "ship",
      primary: true,
      custom: false,
    });
    expect(shipActionOf(facts({ gate: plain }))).toMatchObject({ kind: "open", custom: false });
  });

  test("offers nothing when there is nothing to ship", () => {
    const branch = { loaded: true, available: true, problem: null, any: false };
    expect(shipActionOf(facts({ gate: plain, branch }))).toEqual({ kind: "none" });
  });
});
