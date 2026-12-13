import { COMPACTION_MODES, COMPACT_TOKENS } from "@aven/protocol/compaction";
import {
  BRANCH_PREFIX_MAX,
  normalizeBranchPrefix,
  parseBranchPrefix,
} from "@aven/protocol/thread-branch";
import { z } from "zod";

export const timezoneBody = z.object({ timezone: z.string().trim().min(1).max(64) });

export const branchPrefixBody = z.object({
  branchPrefix: z
    .string()
    .max(BRANCH_PREFIX_MAX + 8)
    .nullable()
    .refine(
      (value) => {
        if (value === null) return true;

        const normalized = normalizeBranchPrefix(value);
        return normalized === null || parseBranchPrefix(normalized) !== null;
      },
      {
        message: `Use letters, numbers, dots, underscores, hyphens, or slashes (up to ${BRANCH_PREFIX_MAX} characters)`,
      },
    ),
});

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
