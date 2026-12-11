import { COMPACTION_MODES, COMPACT_TOKENS } from "@aven/protocol/compaction";
import { z } from "zod";

export const timezoneBody = z.object({ timezone: z.string().trim().min(1).max(64) });

export const followUpsBody = z.object({
  enabled: z.boolean(),
  providerId: z.string().trim().min(1).max(64).nullable(),
  modelId: z.string().trim().min(1).max(200).nullable(),
});

export const compactionBody = z
  .object({
    mode: z.enum(COMPACTION_MODES),
    afterTokens: z.number().int().min(COMPACT_TOKENS.min).max(COMPACT_TOKENS.max).nullable(),
  })
  .refine((body) => body.mode !== "custom" || body.afterTokens !== null, {
    message: "Set a token threshold for custom compaction",
  });

export const NOTICE_IDS = ["beta"] as const;

export const noticeParams = z.object({ id: z.enum(NOTICE_IDS) });
