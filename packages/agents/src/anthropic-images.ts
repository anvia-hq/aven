import type { CompletionModel, CompletionRequest, Message, UserContentPart } from "@anvia/core";
import { base64ImageDimensions } from "@aven/protocol/image-type";
import type { ImageDimensions } from "@aven/protocol/types";

import { proxyCompletionModel } from "./internal/model-proxy";
import { asRecord } from "./values";

export const ANTHROPIC_MAX_IMAGE_EDGE = 8000;
export const ANTHROPIC_MANY_IMAGE_THRESHOLD = 20;
export const ANTHROPIC_MANY_IMAGE_MAX_EDGE = 2000;
export const ANTHROPIC_MAX_IMAGES = 100;

type ImageEntry = {
  index: number;
  dims: ImageDimensions | undefined;
};

const maxEdge = (dims: ImageDimensions | undefined) =>
  dims ? Math.max(dims.width, dims.height) : 0;

function chooseOmissions(entries: readonly ImageEntry[]) {
  const omitted = new Map<number, string>();

  for (const entry of entries) {
    if (entry.dims && maxEdge(entry.dims) > ANTHROPIC_MAX_IMAGE_EDGE) {
      omitted.set(
        entry.index,
        `[Image omitted: ${entry.dims.width}x${entry.dims.height} exceeds Anthropic's ${ANTHROPIC_MAX_IMAGE_EDGE}px dimension limit; crop or resize it to inspect]`,
      );
    }
  }

  const remaining = entries.filter((entry) => !omitted.has(entry.index));

  while (remaining.length > ANTHROPIC_MAX_IMAGES) {
    const oldest = remaining.shift();

    if (!oldest) break;

    omitted.set(
      oldest.index,
      `[Earlier image omitted to stay within Anthropic's ${ANTHROPIC_MAX_IMAGES}-image request limit; re-open it if needed]`,
    );
  }

  const hasOversized = () =>
    remaining.some((entry) => maxEdge(entry.dims) > ANTHROPIC_MANY_IMAGE_MAX_EDGE);

  if (remaining.length > ANTHROPIC_MANY_IMAGE_THRESHOLD && hasOversized()) {
    for (let i = remaining.length - 2; i >= 0; i -= 1) {
      const entry = remaining[i];

      if (!entry?.dims || maxEdge(entry.dims) <= ANTHROPIC_MANY_IMAGE_MAX_EDGE) continue;

      remaining.splice(i, 1);
      const reason = `${entry.dims.width}x${entry.dims.height} exceeds Anthropic's ${ANTHROPIC_MANY_IMAGE_MAX_EDGE}px limit when a request has more than ${ANTHROPIC_MANY_IMAGE_THRESHOLD} images`;
      omitted.set(entry.index, `[Earlier image omitted: ${reason}; re-open it if needed]`);
    }
  }

  while (remaining.length > ANTHROPIC_MANY_IMAGE_THRESHOLD && hasOversized()) {
    const oldest = remaining.shift();

    if (!oldest) break;

    const reason =
      oldest.dims && maxEdge(oldest.dims) > ANTHROPIC_MANY_IMAGE_MAX_EDGE
        ? `${oldest.dims.width}x${oldest.dims.height} exceeds Anthropic's ${ANTHROPIC_MANY_IMAGE_MAX_EDGE}px limit when a request has more than ${ANTHROPIC_MANY_IMAGE_THRESHOLD} images`
        : `request exceeded ${ANTHROPIC_MANY_IMAGE_THRESHOLD} images alongside a large image`;
    omitted.set(oldest.index, `[Earlier image omitted: ${reason}; re-open it if needed]`);
  }

  return omitted;
}

function wireImageDimensions(block: Record<string, unknown>) {
  const source = asRecord(block.source);

  if (source.type !== "base64" || typeof source.data !== "string") return undefined;

  const mediaType = typeof source.media_type === "string" ? source.media_type : undefined;
  return base64ImageDimensions(source.data, mediaType);
}

type WireImageLocation = {
  messageIndex: number;
  array: unknown[];
  slot: number;
  block: Record<string, unknown>;
  dims: ImageDimensions | undefined;
};

function collectWireImages(messages: unknown[]) {
  const locations: WireImageLocation[] = [];

  for (let messageIndex = 0; messageIndex < messages.length; messageIndex += 1) {
    const message = asRecord(messages[messageIndex]);

    if (!Array.isArray(message.content)) continue;

    for (let i = 0; i < message.content.length; i += 1) {
      const block = asRecord(message.content[i]);

      if (block.type === "image") {
        locations.push({
          messageIndex,
          array: message.content,
          slot: i,
          block,
          dims: wireImageDimensions(block),
        });
        continue;
      }

      if (block.type === "tool_result" && Array.isArray(block.content)) {
        for (let j = 0; j < block.content.length; j += 1) {
          const inner = asRecord(block.content[j]);

          if (inner.type === "image") {
            locations.push({
              messageIndex,
              array: block.content,
              slot: j,
              block: inner,
              dims: wireImageDimensions(inner),
            });
          }
        }
      }
    }
  }

  return locations;
}

function isWireThinkingBlock(value: unknown) {
  const block = asRecord(value);
  return block.type === "thinking" || block.type === "redacted_thinking";
}

function stripWireThinkingAfter(messages: unknown[], afterIndex: number) {
  if (!Number.isFinite(afterIndex)) return;

  for (let i = messages.length - 1; i > afterIndex; i -= 1) {
    const message = asRecord(messages[i]);

    if (message.role !== "assistant" || !Array.isArray(message.content)) continue;

    const kept = message.content.filter((block) => !isWireThinkingBlock(block));

    if (kept.length === message.content.length) continue;

    if (kept.length === 0) messages.splice(i, 1);
    else message.content = kept;
  }
}

export function guardAnthropicMessagesBody(body: Record<string, unknown>) {
  if (!Array.isArray(body.messages)) return;

  const locations = collectWireImages(body.messages);

  if (locations.length === 0) return;

  const omitted = chooseOmissions(
    locations.map((location, index) => ({ index, dims: location.dims })),
  );

  if (omitted.size === 0) return;

  let firstMutated = Number.POSITIVE_INFINITY;

  for (const [index, text] of omitted) {
    const location = locations[index];

    if (!location) continue;

    firstMutated = Math.min(firstMutated, location.messageIndex);
    const replacement: Record<string, unknown> = { type: "text", text };

    if (location.block.cache_control !== undefined) {
      replacement.cache_control = location.block.cache_control;
    }

    location.array[location.slot] = replacement;
  }

  stripWireThinkingAfter(body.messages, firstMutated);
}

function isUserImagePart(part: UserContentPart) {
  return (
    part.type === "image" || (part.type === "file" && Boolean(part.mediaType?.startsWith("image/")))
  );
}

function userPartImageDimensions(part: UserContentPart) {
  if (part.type === "image") {
    const data = part.image.type === "data" ? part.image.data : undefined;
    return typeof data === "string" ? base64ImageDimensions(data, part.mediaType) : undefined;
  }

  if (part.type === "file" && part.mediaType?.startsWith("image/")) {
    const data = part.data.type === "data" ? part.data.data : undefined;
    return typeof data === "string" ? base64ImageDimensions(data, part.mediaType) : undefined;
  }

  return null;
}

function isToolResultImageItem(item: unknown) {
  const record = asRecord(item);

  if (record.type === "image") return true;

  return (
    record.type === "file" &&
    typeof record.mediaType === "string" &&
    record.mediaType.startsWith("image/")
  );
}

function toolResultItemDimensions(item: unknown) {
  const record = asRecord(item);

  if (record.type === "file") {
    const mediaType = typeof record.mediaType === "string" ? record.mediaType : "";

    if (!mediaType.startsWith("image/")) return null;

    const data = asRecord(record.data);
    return data.type === "data" && typeof data.data === "string"
      ? base64ImageDimensions(data.data, mediaType)
      : undefined;
  }

  if (record.type === "image") {
    const mediaType = typeof record.mediaType === "string" ? record.mediaType : undefined;
    const image = asRecord(record.image);

    if (image.type === "data" && typeof image.data === "string") {
      return base64ImageDimensions(image.data, mediaType);
    }

    const data = asRecord(record.data);

    if (data.type === "data" && typeof data.data === "string") {
      return base64ImageDimensions(data.data, mediaType);
    }

    return undefined;
  }

  return null;
}

function stripChatReasoningAfter(history: Message[], afterIndex: number): Message[] {
  if (!Number.isFinite(afterIndex)) return history;

  return history.flatMap((message, index): Message[] => {
    if (
      index <= afterIndex ||
      message.role !== "assistant" ||
      typeof message.content === "string"
    ) {
      return [message];
    }

    const content = message.content.filter((part) => part.type !== "reasoning");

    if (content.length === message.content.length) return [message];

    return content.length > 0 ? [{ ...message, content }] : [];
  });
}

export function guardAnthropicChatHistory(history: Message[]): Message[] {
  const entries: ImageEntry[] = [];
  let cursor = 0;

  for (const message of history) {
    if (message.role === "user" && Array.isArray(message.content)) {
      for (const part of message.content) {
        const dims = userPartImageDimensions(part);

        if (dims !== null) {
          entries.push({ index: cursor, dims });
          cursor += 1;
        }
      }
      continue;
    }

    if (message.role === "tool" && Array.isArray(message.content)) {
      for (const part of message.content) {
        if (part.type === "tool-result" && part.output.type === "content") {
          for (const item of part.output.value) {
            const dims = toolResultItemDimensions(item);

            if (dims !== null) {
              entries.push({ index: cursor, dims });
              cursor += 1;
            }
          }
        }
      }
    }
  }

  if (entries.length === 0) return history;

  const omitted = chooseOmissions(entries);

  if (omitted.size === 0) return history;

  let index = 0;
  let firstMutated = Number.POSITIVE_INFINITY;
  const updated = history.map((message, messageIndex) => {
    if (message.role === "user" && Array.isArray(message.content)) {
      let changed = false;
      const content: UserContentPart[] = message.content.map((part) => {
        if (!isUserImagePart(part)) return part;

        const replacement = omitted.get(index);
        index += 1;

        if (!replacement) return part;

        changed = true;
        return { type: "text", text: replacement };
      });

      if (!changed) return message;

      firstMutated = Math.min(firstMutated, messageIndex);
      return { ...message, content };
    }

    if (message.role === "tool" && Array.isArray(message.content)) {
      let changed = false;
      const content = message.content.map((part) => {
        if (part.type !== "tool-result" || part.output.type !== "content") return part;

        let partChanged = false;
        const value = part.output.value.map((item: (typeof part.output.value)[number]) => {
          if (!isToolResultImageItem(item)) return item;

          const replacement = omitted.get(index);
          index += 1;

          if (!replacement) return item;

          partChanged = true;
          return { type: "text" as const, text: replacement };
        });

        if (!partChanged) return part;

        changed = true;
        return { ...part, output: { type: "content", value } };
      });

      if (!changed) return message;

      firstMutated = Math.min(firstMutated, messageIndex);
      return { ...message, content };
    }

    return message;
  });

  return stripChatReasoningAfter(updated, firstMutated);
}

export function withAnthropicImages<T extends CompletionModel>(model: T): T {
  const wrap = (call: (...args: unknown[]) => unknown, ...args: unknown[]) => {
    const request = args[0] as CompletionRequest;
    return call(
      { ...request, chatHistory: guardAnthropicChatHistory(request.chatHistory) },
      ...args.slice(1),
    );
  };
  return proxyCompletionModel(model, {
    completion: wrap,
    streamCompletion: wrap,
    traceRequest: wrap,
  });
}
