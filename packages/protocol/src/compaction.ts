export const COMPACT_PROMPT = "/compact";
export const COMPACTED = "Compacted the conversation: the earlier turns are now a summary.";
export const NOTHING_TO_COMPACT = "There is nothing to compact yet.";
export const COMPACTION_MODES = ["auto", "custom", "disabled"] as const;
export const COMPACT_TOKENS = { min: 1_000, max: 2_000_000 } as const;
export const DEFAULT_CUSTOM_COMPACT_TOKENS = 50_000;

export function parseCompactionTokens(text: string): number | null {
  const trimmed = text.trim();

  if (!trimmed) return null;

  const value = Number(trimmed);

  if (!Number.isInteger(value) || value < COMPACT_TOKENS.min || value > COMPACT_TOKENS.max) {
    return null;
  }

  return value;
}
