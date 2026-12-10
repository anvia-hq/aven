export const COMPACT_PROMPT = "/compact";
export const COMPACTED = "Compacted the conversation: the earlier turns are now a summary.";
export const NOTHING_TO_COMPACT = "There is nothing to compact yet.";
export const COMPACTION_MODES = ["auto", "custom", "disabled"] as const;
export const COMPACT_TOKENS = { min: 1_000, max: 2_000_000 } as const;
