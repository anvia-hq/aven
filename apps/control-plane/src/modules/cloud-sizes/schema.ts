import { CLOUD_MACHINE_SIZE_ID } from "@aven/protocol/runtimes";
import { z } from "zod";

export const cloudMachineSizeSchema = z.object({
  id: z
    .string()
    .trim()
    .min(1)
    .max(32)
    .regex(CLOUD_MACHINE_SIZE_ID, "Size ID must be lowercase letters, digits, or hyphens"),
  label: z.string().trim().min(1).max(60),
  vcpus: z.number().int().min(1).max(128),
  memoryGb: z.number().int().min(1).max(512),
  diskGb: z.number().int().min(1).max(2048),
});

export const saveCloudMachineSizesBody = z
  .object({
    defaultSizeId: z.string().trim().min(1).max(32),
    sizes: z.array(cloudMachineSizeSchema).min(1).max(20),
  })
  .superRefine((value, ctx) => {
    const seen = new Set<string>();

    for (const [index, size] of value.sizes.entries()) {
      if (seen.has(size.id)) {
        ctx.addIssue({
          code: "custom",
          path: ["sizes", index, "id"],
          message: `Duplicate size ID "${size.id}"`,
        });
      }

      seen.add(size.id);
    }

    if (!seen.has(value.defaultSizeId)) {
      ctx.addIssue({
        code: "custom",
        path: ["defaultSizeId"],
        message: "Default size must be one of the configured sizes",
      });
    }
  });

export type SaveCloudMachineSizesBody = z.infer<typeof saveCloudMachineSizesBody>;
