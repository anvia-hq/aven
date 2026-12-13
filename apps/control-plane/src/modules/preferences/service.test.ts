import { afterAll, beforeAll, describe, expect, test } from "bun:test";

const run = process.env.DATABASE_URL ? describe : describe.skip;

run("preferencesService (postgres)", async () => {
  const { db } = await import("@aven/db/client");
  const { users } = await import("@aven/db/schema/users");
  const { eq } = await import("drizzle-orm");
  const { UnprocessableError } = await import("@aven/server-kit/errors");
  const { preferencesService } = await import("./service");

  const alice = `u-pref-${crypto.randomUUID().slice(0, 8)}`;

  beforeAll(async () => {
    await db.insert(users).values({ id: alice, name: "Alice", email: `${alice}@aven.test` });
  });

  afterAll(async () => {
    await db.delete(users).where(eq(users.id, alice));
  });

  test("a person has the server's timezone until they choose one, and then theirs, which can change", async () => {
    const first = await preferencesService.get(alice);
    expect(first.timezone).toBeNull();
    expect(await preferencesService.timezone(alice)).toBe(first.defaultTimezone);

    await preferencesService.setTimezone(alice, "Asia/Jakarta");
    expect(await preferencesService.timezone(alice)).toBe("Asia/Jakarta");
    await preferencesService.setTimezone(alice, "America/New_York");
    expect((await preferencesService.get(alice)).timezone).toBe("America/New_York");
  });

  test("a dismissed notice is kept once, per person", async () => {
    expect((await preferencesService.get(alice)).dismissedNotices).toEqual([]);
    await preferencesService.dismissNotice(alice, "beta");
    await preferencesService.dismissNotice(alice, "beta");
    expect((await preferencesService.get(alice)).dismissedNotices).toEqual(["beta"]);
  });

  test("a name that is not a timezone is refused, and the choice stays", async () => {
    await preferencesService.setTimezone(alice, "Europe/Paris");
    await expect(preferencesService.setTimezone(alice, "Mars/Olympus")).rejects.toBeInstanceOf(
      UnprocessableError,
    );
    expect(await preferencesService.timezone(alice)).toBe("Europe/Paris");
  });
  test("a browser's timezone is kept only when none is chosen, and never replaces a choice", async () => {
    const bea = `u-pref-b-${crypto.randomUUID().slice(0, 8)}`;
    await db.insert(users).values({ id: bea, name: "Bea", email: `${bea}@aven.test` });
    try {
      expect(await preferencesService.setDefaultTimezone(bea, "Asia/Tokyo")).toEqual({
        timezone: "Asia/Tokyo",
      });

      await preferencesService.setTimezone(bea, "Europe/Paris");
      expect(await preferencesService.setDefaultTimezone(bea, "Asia/Tokyo")).toEqual({
        timezone: "Europe/Paris",
      });
      await expect(
        preferencesService.setDefaultTimezone(bea, "Mars/Olympus"),
      ).rejects.toBeInstanceOf(UnprocessableError);
    } finally {
      await db.delete(users).where(eq(users.id, bea));
    }
  });

  test("follow-up suggestions are off until a person turns them on, with their model, and keep the timezone", async () => {
    expect((await preferencesService.followUps(alice)).enabled).toBe(false);
    await preferencesService.setTimezone(alice, "Asia/Jakarta");
    await preferencesService.setFollowUps(alice, {
      enabled: true,
      providerId: "p1",
      modelId: "small",
    });
    expect(await preferencesService.followUps(alice)).toEqual({
      enabled: true,
      providerId: "p1",
      modelId: "small",
      serverModel: null,
    });
    expect(await preferencesService.timezone(alice)).toBe("Asia/Jakarta");
  });

  test("a server's small model is offered without its key", async () => {
    process.env.SMALL_MODEL_API_KEY = "sk-server-secret";
    process.env.SMALL_MODEL_ID = "small-1";
    try {
      const { followUps } = await preferencesService.get(alice);
      expect(followUps.serverModel).toEqual({ provider: "anthropic", modelId: "small-1" });
      expect(JSON.stringify(followUps)).not.toContain("sk-server-secret");
    } finally {
      delete process.env.SMALL_MODEL_API_KEY;
      delete process.env.SMALL_MODEL_ID;
    }
  });

  test("thread compaction defaults to auto and stores custom token limits or disabled", async () => {
    expect(await preferencesService.compaction(alice)).toEqual({
      mode: "auto",
      afterTokens: null,
    });
    expect(
      await preferencesService.setCompaction(alice, { mode: "custom", afterTokens: 45_000 }),
    ).toEqual({ mode: "custom", afterTokens: 45_000 });
    expect(
      await preferencesService.setCompaction(alice, { mode: "disabled", afterTokens: null }),
    ).toEqual({ mode: "disabled", afterTokens: null });
    expect(
      await preferencesService.setCompaction(alice, { mode: "auto", afterTokens: 45_000 }),
    ).toEqual({ mode: "auto", afterTokens: null });
  });

  test("branch prefix defaults to null, normalizes slashes, rejects invalid refs, and resets cleanly", async () => {
    expect(await preferencesService.branchPrefix(alice)).toBeNull();
    expect(await preferencesService.setBranchPrefix(alice, " /feat/indra/ ")).toEqual({
      branchPrefix: "feat/indra",
    });
    expect((await preferencesService.get(alice)).branchPrefix).toBe("feat/indra");
    await expect(preferencesService.setBranchPrefix(alice, "bad..ref")).rejects.toThrow(
      "Invalid branch prefix",
    );
    expect(await preferencesService.setBranchPrefix(alice, "   ")).toEqual({
      branchPrefix: null,
    });
  });
});
