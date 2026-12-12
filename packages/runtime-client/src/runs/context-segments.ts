import {
  estimateContextBreakdown,
  scaleContextBreakdown,
  type ContextBreakdownSource,
} from "@anvia/core";
import { CONTEXT_SEGMENT_IDS } from "@aven/protocol/context-segments";
import type { ContextSegment, ContextSegmentId } from "@aven/protocol/types";

const KNOWN_SEGMENTS: ReadonlySet<string> = new Set(CONTEXT_SEGMENT_IDS);

export function segmentsOf(
  request: ContextBreakdownSource,
  usedTokens: number,
): ContextSegment[] | undefined {
  if (usedTokens <= 0) return undefined;

  try {
    const whole: ContextBreakdownSource = {
      ...request,
      chatHistory: request.chatHistory ?? [],
      documents: request.documents ?? [],
      tools: request.tools ?? [],
      providerTools: request.providerTools ?? [],
    };
    const scaled = scaleContextBreakdown(estimateContextBreakdown(whole), usedTokens);
    const segments = scaled.segments.flatMap((segment) =>
      segment.tokens > 0 && KNOWN_SEGMENTS.has(segment.id)
        ? [{ id: segment.id as ContextSegmentId, tokens: segment.tokens }]
        : [],
    );
    return segments.length > 0 ? segments : undefined;
  } catch {
    return undefined;
  }
}
