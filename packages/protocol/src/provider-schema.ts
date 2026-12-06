import { z } from "zod";

import { CUSTOM_WIRE_PROTOCOLS } from "./runtime-wire";

export const providerName = z.string().trim().min(1).max(100);
export const providerModelId = z.string().trim().min(1).max(200);

export const providerBaseUrlInput = z.url({ protocol: /^https?$/ }).max(500);

export const providerBaseUrl = providerBaseUrlInput.transform((value) => value.replace(/\/+$/, ""));

export const customWireProtocol = z.enum(CUSTOM_WIRE_PROTOCOLS);

export const catalogVendor = z.string().trim().min(1).max(100);

export const customModelSpec = z.object({
  id: providerModelId,
  label: z.string().trim().min(1).max(200).optional(),
  contextWindow: z.number().int().min(1024).max(10_000_000).optional(),
  maxOutputTokens: z.number().int().min(1).max(2_000_000).optional(),
  supportsImages: z.boolean().optional(),
  effortLevels: z.array(z.string().trim().min(1).max(40)).max(16).nullable().optional(),
  defaultEffort: z.string().trim().min(1).max(40).nullable().optional(),
  wireProtocol: customWireProtocol.optional(),
});

export const customModelsList = z
  .array(customModelSpec)
  .max(100)
  .refine(
    (items) => new Set(items.map((item) => item.id)).size === items.length,
    "Duplicate custom model id",
  );
