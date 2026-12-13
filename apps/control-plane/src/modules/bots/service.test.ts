import { afterAll, beforeAll, describe, expect, test } from "bun:test";

import { BOT_LIMIT } from "@aven/protocol/bots";

const run = process.env.DATABASE_URL ? describe : describe.skip;

run("botsService (postgres)", async () => {
  const { db } = await import("@aven/db/client");
  const { users } = await import("@aven/db/schema/users");
  const { eq, inArray } = await import("drizzle-orm");
  const { bots } = await import("@aven/db/schema/bots");
  const { botGoals } = await import("@aven/db/schema/bot-goals");
  const { botSchedules } = await import("@aven/db/schema/bot-schedules");
  const { providers } = await import("@aven/db/schema/providers");
  const { encryptSecret } = await import("@aven/server-kit/crypto");
  const { UnprocessableError } = await import("@aven/server-kit/errors");
  const { botsService } = await import("./service");

  const suffix = crypto.randomUUID().slice(0, 8);
  const alice = `u-alice-${suffix}`;
  const bob = `u-bob-${suffix}`;

  let previousCatalogUrl: string | undefined;

  beforeAll(async () => {
    previousCatalogUrl = process.env.MODEL_CATALOG_URL;
    process.env.MODEL_CATALOG_URL = "";
    await db.insert(users).values([
      { id: alice, name: "Alice", email: `${alice}@aven.test` },
      { id: bob, name: "Bob", email: `${bob}@aven.test` },
    ]);
  });

  afterAll(async () => {
    if (previousCatalogUrl === undefined) delete process.env.MODEL_CATALOG_URL;
    else process.env.MODEL_CATALOG_URL = previousCatalogUrl;

    await db.delete(users).where(inArray(users.id, [alice, bob]));
  });

  test("a person always has a main bot, made once", async () => {
    const [first, ...rest] = await botsService.list(alice);
    expect(rest).toEqual([]);
    expect(first?.isMain).toBe(true);
    expect(first?.name).toBe("Aven");

    const again = await Promise.all([botsService.list(alice), botsService.list(alice)]);
    for (const bots of again) expect(bots.map((bot) => bot.id)).toEqual([first!.id]);
  });

  test("name, avatar and instruction can be changed, and what is left out stays", async () => {
    const [main] = await botsService.list(alice);
    const changed = await botsService.update(alice, main!.id, { name: "Pip", avatar: "🐦" });
    expect(changed).toMatchObject({ name: "Pip", avatar: "🐦", instruction: main!.instruction });
    expect((await botsService.list(alice))[0]).toMatchObject({ name: "Pip", isMain: true });
  });

  test("a bot's description is its own, starts empty, and can be written and cleared", async () => {
    const [main] = await botsService.list(alice);
    expect(main?.description).toBe("");
    const written = await botsService.update(alice, main!.id, { description: "Your companion" });
    expect(written).toMatchObject({ description: "Your companion", name: main!.name });
    expect(await botsService.update(alice, main!.id, { description: "" })).toMatchObject({
      description: "",
    });
  });

  test("bots are scoped to their person", async () => {
    const [mine] = await botsService.list(alice);
    const [theirs] = await botsService.list(bob);
    expect(theirs!.id).not.toBe(mine!.id);
    expect(theirs!.name).toBe("Aven");
    expect(await botsService.get(bob, mine!.id)).toBeNull();
    expect(await botsService.update(bob, mine!.id, { name: "Mine now" })).toBeNull();
  });

  test("a bot made for a person is theirs, not the main one, and answers with their default model", async () => {
    const made = await botsService.create(alice, {
      name: "Scout",
      instruction: "You research.",
      description: "Looks things up.",
    });
    expect(made).toMatchObject({
      name: "Scout",
      instruction: "You research.",
      description: "Looks things up.",
      avatar: "",
      isMain: false,
      providerId: null,
      modelId: null,
    });

    const [first, ...others] = await botsService.list(alice);
    expect(first?.isMain).toBe(true);
    expect(others.map((bot) => bot.id)).toContain(made.id);
    expect((await botsService.list(bob)).map((bot) => bot.id)).not.toContain(made.id);
    expect(await botsService.get(bob, made.id)).toBeNull();
  });

  test("a person can have only so many bots", async () => {
    const carol = `u-carol-${suffix}`;
    await db.insert(users).values({ id: carol, name: "Carol", email: `${carol}@aven.test` });
    try {
      await botsService.list(carol);
      for (let i = 1; i < BOT_LIMIT; i++) {
        await botsService.create(carol, { name: `Bot ${i}`, instruction: "x" });
      }
      expect(await botsService.list(carol)).toHaveLength(BOT_LIMIT);
      await expect(
        botsService.create(carol, { name: "One too many", instruction: "x" }),
      ).rejects.toThrow(UnprocessableError);
      expect(await botsService.list(carol)).toHaveLength(BOT_LIMIT);
    } finally {
      await db.delete(users).where(eq(users.id, carol));
    }
  });

  test("a bot has a handle of its own that stays when it is renamed: main for the main bot, a slug of the name for the rest, numbered when taken", async () => {
    const erin = `u-erin-${suffix}`;
    await db.insert(users).values({ id: erin, name: "Erin", email: `${erin}@aven.test` });
    try {
      const [main] = await botsService.list(erin);
      expect(main?.handle).toBe("main");
      const first = await botsService.create(erin, { name: "Data Analyst!", instruction: "x" });
      const second = await botsService.create(erin, { name: "data analyst", instruction: "x" });
      const reserved = await botsService.create(erin, { name: "Main", instruction: "x" });
      expect([first.handle, second.handle, reserved.handle]).toEqual([
        "data-analyst",
        "data-analyst-2",
        "main-bot",
      ]);

      await botsService.update(erin, first.id, { name: "Scout" });
      expect((await botsService.get(erin, first.id))?.handle).toBe("data-analyst");
      const other = await botsService.create(alice, { name: "Data Analyst", instruction: "x" });
      expect(other.handle).toBe("data-analyst");
    } finally {
      await db.delete(users).where(eq(users.id, erin));
    }
  });

  test("bots made at once still stop at the limit", async () => {
    const dave = `u-dave-${suffix}`;
    await db.insert(users).values({ id: dave, name: "Dave", email: `${dave}@aven.test` });
    try {
      await botsService.list(dave);
      const attempts = await Promise.allSettled(
        Array.from({ length: BOT_LIMIT + 5 }, (_, i) =>
          botsService.create(dave, { name: `Bot ${i}`, instruction: "x" }),
        ),
      );
      expect(attempts.filter((attempt) => attempt.status === "fulfilled")).toHaveLength(
        BOT_LIMIT - 1,
      );
      expect(await botsService.list(dave)).toHaveLength(BOT_LIMIT);
    } finally {
      await db.delete(users).where(eq(users.id, dave));
    }
  });

  test("a change that is not about the model leaves it alone, even one that can no longer be checked", async () => {
    const erin = `u-erin-${suffix}`;
    await db.insert(users).values({ id: erin, name: "Erin", email: `${erin}@aven.test` });
    try {
      const [main] = await botsService.list(erin);
      const provider = await addProvider(erin, "Erin's");
      await db
        .update(bots)
        .set({ providerId: provider.id, modelId: "fast-1", reasoningEffort: "no-longer-offered" })
        .where(eq(bots.id, main!.id));
      await expect(
        botsService.update(erin, main!.id, { reasoningEffort: "no-longer-offered" }),
      ).rejects.toThrow();

      const renamed = await botsService.update(erin, main!.id, { name: "Pip", description: "Hi" });
      expect(renamed).toMatchObject({
        name: "Pip",
        description: "Hi",
        providerId: provider.id,
        modelId: "fast-1",
        reasoningEffort: "no-longer-offered",
      });
      expect(await botsService.update(erin, main!.id, {})).toMatchObject({ name: "Pip" });
    } finally {
      await db.delete(users).where(eq(users.id, erin));
    }
  });

  const addProvider = async (userId: string, name: string) => {
    const [row] = await db
      .insert(providers)
      .values({
        userId,
        kind: "openai-compatible",
        name,
        baseUrl: "http://localhost:1/v1",
        modelId: "default-1",
      })
      .returning();
    return row!;
  };

  test("a bot's model is one of its person's providers and one of its models", async () => {
    const [main] = await botsService.list(alice);
    expect(main).toMatchObject({ providerId: null, modelId: null });
    const mine = await addProvider(alice, "Mine");

    const chosen = await botsService.update(alice, main!.id, {
      providerId: mine.id,
      modelId: "fast-1",
    });
    expect(chosen).toMatchObject({ providerId: mine.id, modelId: "fast-1" });

    const other = await addProvider(alice, "Other");
    expect(await botsService.update(alice, main!.id, { providerId: other.id })).toMatchObject({
      providerId: other.id,
      modelId: null,
    });
    await botsService.update(alice, main!.id, { providerId: mine.id, modelId: "fast-1" });
    expect(await botsService.update(alice, main!.id, { providerId: null })).toMatchObject({
      providerId: null,
      modelId: null,
    });
  });

  test("a bot cannot be given somebody else's provider", async () => {
    const [main] = await botsService.list(alice);
    const theirs = await addProvider(bob, "Bob's");
    await expect(
      botsService.update(alice, main!.id, { providerId: theirs.id }),
    ).rejects.toBeInstanceOf(UnprocessableError);
    expect((await botsService.get(alice, main!.id))?.providerId).toBeNull();
  });

  test("a provider that is removed leaves the bot on the default, with no stale model", async () => {
    const [main] = await botsService.list(alice);
    const doomed = await addProvider(alice, "Doomed");
    await botsService.update(alice, main!.id, { providerId: doomed.id, modelId: "gone-1" });
    await db.delete(providers).where(eq(providers.id, doomed.id));
    expect(await botsService.get(alice, main!.id)).toMatchObject({
      providerId: null,
      modelId: null,
    });
  });

  const addOpenAi = async (userId: string) => {
    const [row] = await db
      .insert(providers)
      .values({
        userId,
        kind: "openai",
        name: "OpenAI",
        modelId: "gpt-5",
        apiKeyEncrypted: encryptSecret("sk-test"),
      })
      .returning();
    return row!;
  };

  test("a reasoning effort must be one the bot's model takes", async () => {
    const [main] = await botsService.list(alice);
    const openai = await addOpenAi(alice);
    await botsService.update(alice, main!.id, { providerId: openai.id, modelId: "gpt-5" });

    const set = await botsService.update(alice, main!.id, { reasoningEffort: "high" });
    expect(set).toMatchObject({ providerId: openai.id, modelId: "gpt-5", reasoningEffort: "high" });
    await expect(botsService.update(alice, main!.id, { reasoningEffort: "turbo" })).rejects.toThrow(
      'does not support the "turbo" reasoning effort',
    );
    expect((await botsService.get(alice, main!.id))?.reasoningEffort).toBe("high");

    const compatible = await addProvider(alice, "Compatible");
    await expect(
      botsService.update(alice, main!.id, {
        providerId: compatible.id,
        modelId: "any",
        reasoningEffort: "high",
      }),
    ).rejects.toBeInstanceOf(UnprocessableError);
    await botsService.update(alice, main!.id, { providerId: null });
  });

  test("a changed model starts without an effort, and a bot on the default has none", async () => {
    const [main] = await botsService.list(alice);
    const openai = await addOpenAi(alice);
    await botsService.update(alice, main!.id, {
      providerId: openai.id,
      modelId: "gpt-5",
      reasoningEffort: "low",
    });
    expect(
      await botsService.update(alice, main!.id, { modelId: "o3", reasoningEffort: "high" }),
    ).toMatchObject({ modelId: "o3", reasoningEffort: "high" });
    expect(await botsService.update(alice, main!.id, { modelId: "gpt-5" })).toMatchObject({
      modelId: "gpt-5",
      reasoningEffort: null,
    });

    await botsService.update(alice, main!.id, { reasoningEffort: "medium" });
    expect(await botsService.update(alice, main!.id, { name: "Pip" })).toMatchObject({
      reasoningEffort: "medium",
    });
    expect(await botsService.update(alice, main!.id, { providerId: null })).toMatchObject({
      providerId: null,
      reasoningEffort: null,
    });
  });

  test("a bot is made with no computer, and can be given one and drop it again", async () => {
    const made = await botsService.create(alice, {
      name: "Quiet",
      instruction: "You only talk.",
    });
    expect(made).toMatchObject({ hasComputer: false, runtimeId: null });
    expect(await botsService.update(alice, made.id, { hasComputer: true })).toMatchObject({
      hasComputer: true,
      runtimeId: null,
    });
    expect(await botsService.update(alice, made.id, { hasComputer: false })).toMatchObject({
      hasComputer: false,
      runtimeId: null,
    });
    expect(await botsService.update(alice, made.id, { name: "Quiet" })).toMatchObject({
      hasComputer: false,
      runtimeId: null,
    });
    await botsService.remove(alice, made.id);
  });

  test("the size at which the chat is summarized can be set and cleared", async () => {
    const [main] = await botsService.list(alice);
    expect(main?.compactAfterTokens).toBeNull();
    expect(await botsService.update(alice, main!.id, { compactAfterTokens: 40_000 })).toMatchObject(
      { compactAfterTokens: 40_000 },
    );
    expect(await botsService.update(alice, main!.id, { name: "Pip" })).toMatchObject({
      compactAfterTokens: 40_000,
    });
    expect(await botsService.update(alice, main!.id, { compactAfterTokens: null })).toMatchObject({
      compactAfterTokens: null,
    });
  });

  test("a bot needs attention for the most pressing of its question, blocked goal, failed schedule and unread message", async () => {
    const frank = `u-frank-${suffix}`;
    await db.insert(users).values({ id: frank, name: "Frank", email: `${frank}@aven.test` });
    try {
      const [main] = await botsService.list(frank);
      const id = main!.id;
      const attentionOf = async () =>
        (await botsService.list(frank)).find((bot) => bot.id === id)?.attention;

      expect(await attentionOf()).toBeNull();

      await botsService.markSaid(id, false);
      expect(await attentionOf()).toMatchObject({ reason: "message" });
      expect(await botsService.markRead(frank, id)).toBe(id);
      expect(await attentionOf()).toBeNull();
      expect(await botsService.markRead(bob, id)).toBeNull();

      await Bun.sleep(5);
      await botsService.markSaid(id, true);
      const [goal] = await db
        .insert(botGoals)
        .values({
          userId: frank,
          botId: id,
          objective: "Ship it",
          checks: [],
          phase: "blocked",
          maxRounds: 20,
        })
        .returning();
      const [schedule] = await db
        .insert(botSchedules)
        .values({
          userId: frank,
          botId: id,
          name: "Daily",
          cron: "0 9 * * *",
          timezone: "Asia/Jakarta",
          prompt: "x",
          enabled: true,
          lastStatus: "failed",
        })
        .returning();

      expect(await attentionOf()).toEqual({ reason: "question", since: expect.any(String) });
      await botsService.answerQuestion(id);
      expect(await attentionOf()).toMatchObject({ reason: "goal" });

      await db.update(botGoals).set({ phase: "running" }).where(eq(botGoals.id, goal!.id));
      expect(await attentionOf()).toMatchObject({ reason: "schedule" });

      await db
        .update(botSchedules)
        .set({ lastStatus: "busy" })
        .where(eq(botSchedules.id, schedule!.id));
      expect(await attentionOf()).toMatchObject({ reason: "message" });

      await db
        .update(botSchedules)
        .set({ lastStatus: "missed" })
        .where(eq(botSchedules.id, schedule!.id));
      expect(await attentionOf()).toMatchObject({ reason: "schedule" });

      await db
        .update(botSchedules)
        .set({ enabled: false })
        .where(eq(botSchedules.id, schedule!.id));
      expect(await attentionOf()).toMatchObject({ reason: "message" });

      await botsService.markRead(frank, id);
      expect(await attentionOf()).toBeNull();
    } finally {
      await db.delete(users).where(eq(users.id, frank));
    }
  });

  test("a bot's attention is computed for the person asking, not stored", async () => {
    const grace = `u-grace-${suffix}`;
    await db.insert(users).values({ id: grace, name: "Grace", email: `${grace}@aven.test` });
    try {
      const [mine] = await botsService.list(grace);
      await botsService.markSaid(mine!.id, true);
      expect((await botsService.list(grace))[0]?.attention).toMatchObject({ reason: "question" });
      expect((await botsService.get(grace, mine!.id))?.attention).toBeNull();
    } finally {
      await db.delete(users).where(eq(users.id, grace));
    }
  });
});
