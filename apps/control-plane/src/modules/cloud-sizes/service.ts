import { db } from "@aven/db/client";
import { platformSettings } from "@aven/db/schema/platform-settings";
import { defaultCloudMachineSizeCatalog } from "@aven/protocol/runtimes";
import type { CloudMachineSize, CloudMachineSizeCatalog } from "@aven/protocol/types";
import { eq } from "drizzle-orm";

import { saveCloudMachineSizesBody } from "./schema";

const KEY = "cloud_machine_sizes";

async function stored(): Promise<CloudMachineSizeCatalog | null> {
  const [row] = await db
    .select({ value: platformSettings.value })
    .from(platformSettings)
    .where(eq(platformSettings.key, KEY));

  if (!row) return null;

  try {
    const parsed = saveCloudMachineSizesBody.safeParse(JSON.parse(row.value));
    return parsed.success ? parsed.data : null;
  } catch {
    console.error(`The saved Aven Cloud machine sizes are not a readable value (${KEY})`);
    return null;
  }
}

export const cloudSizesService = {
  async current(): Promise<CloudMachineSizeCatalog> {
    return (await stored()) ?? defaultCloudMachineSizeCatalog();
  },

  async save(body: CloudMachineSizeCatalog): Promise<CloudMachineSizeCatalog> {
    const parsed = saveCloudMachineSizesBody.parse(body);
    const value = JSON.stringify(parsed);

    await db
      .insert(platformSettings)
      .values({ key: KEY, value })
      .onConflictDoUpdate({ target: platformSettings.key, set: { value, updatedAt: new Date() } });
    return this.current();
  },

  async reset(): Promise<CloudMachineSizeCatalog> {
    await db.delete(platformSettings).where(eq(platformSettings.key, KEY));
    return this.current();
  },

  async has(sizeId: string): Promise<boolean> {
    const catalog = await this.current();
    return catalog.sizes.some((size) => size.id === sizeId);
  },

  async resolve(requestedSizeId?: string | null): Promise<CloudMachineSize> {
    const catalog = await this.current();

    if (requestedSizeId) {
      const explicit = catalog.sizes.find((size) => size.id === requestedSizeId);

      if (explicit) return explicit;
    }

    return (
      catalog.sizes.find((size) => size.id === catalog.defaultSizeId) ??
      catalog.sizes[0] ??
      defaultCloudMachineSizeCatalog().sizes[0]!
    );
  },
};
