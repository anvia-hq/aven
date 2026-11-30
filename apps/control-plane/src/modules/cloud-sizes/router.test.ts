import { afterAll, describe, expect, test } from "bun:test";
import { Elysia } from "elysia";

import { errorsRouter } from "@aven/server-kit/errors-router";

import { keepPlatformSettings } from "../../testing/kept-platform-settings";
import { cloudSizesRouter } from "./router";

const run = process.env.DATABASE_URL ? describe : describe.skip;

run("cloud machine sizes router authorization (real postgres)", async () => {
  keepPlatformSettings(["cloud_machine_sizes"], { cleared: true });

  const { signUp } = await import("../../testing/sign-up");
  const server = new Elysia().use(errorsRouter).use(cloudSizesRouter).listen({ port: 0 });
  const base = `http://localhost:${server.server?.port}`;
  const owner = await signUp("sizes-owner");
  const member = await signUp("sizes-member");

  afterAll(async () => {
    await server.stop(true);
    await owner.remove();
    await member.remove();
  });

  const asPlatformOwner = async <T>(email: string, work: () => Promise<T>) => {
    const previous = process.env.PLATFORM_OWNER_EMAILS;
    process.env.PLATFORM_OWNER_EMAILS = email;
    try {
      return await work();
    } finally {
      if (previous === undefined) delete process.env.PLATFORM_OWNER_EMAILS;
      else process.env.PLATFORM_OWNER_EMAILS = previous;
    }
  };

  test("GET requires auth and is readable by non-owners; PUT and DELETE require platform owner", async () => {
    const anon = await fetch(`${base}/platform/cloud/sizes`);
    expect(anon.status).toBe(401);

    await asPlatformOwner(owner.email, async () => {
      const readMember = await fetch(`${base}/platform/cloud/sizes`, {
        headers: { authorization: `Bearer ${member.token}` },
      });
      expect(readMember.status).toBe(200);
      expect(await readMember.json()).toMatchObject({ defaultSizeId: "default" });

      const payload = {
        defaultSizeId: "custom",
        sizes: [{ id: "custom", label: "Custom", vcpus: 6, memoryGb: 12, diskGb: 60 }],
      };
      const putMember = await fetch(`${base}/platform/cloud/sizes`, {
        method: "PUT",
        headers: {
          authorization: `Bearer ${member.token}`,
          "content-type": "application/json",
        },
        body: JSON.stringify(payload),
      });
      expect(putMember.status).toBe(403);

      const deleteMember = await fetch(`${base}/platform/cloud/sizes`, {
        method: "DELETE",
        headers: { authorization: `Bearer ${member.token}` },
      });
      expect(deleteMember.status).toBe(403);

      const putOwner = await fetch(`${base}/platform/cloud/sizes`, {
        method: "PUT",
        headers: {
          authorization: `Bearer ${owner.token}`,
          "content-type": "application/json",
        },
        body: JSON.stringify(payload),
      });
      expect(putOwner.status).toBe(200);
      expect(await putOwner.json()).toEqual(payload);

      const deleteOwner = await fetch(`${base}/platform/cloud/sizes`, {
        method: "DELETE",
        headers: { authorization: `Bearer ${owner.token}` },
      });
      expect(deleteOwner.status).toBe(200);
      expect(await deleteOwner.json()).toMatchObject({ defaultSizeId: "default" });
    });
  });
});
