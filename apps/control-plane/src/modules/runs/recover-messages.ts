import type { JsonValue, Message } from "@anvia/core";
import type { ChatMessage } from "@aven/protocol/types";

function userText(message: ChatMessage) {
  return message.parts.flatMap((part) => (part.type === "text" ? [part.text] : [])).join("");
}

function assistantText(message: ChatMessage) {
  return message.parts
    .flatMap((part) => (part.type === "text" && part.text.trim() ? [part.text] : []))
    .join("\n\n");
}

export function recoverMessages(unsaved: readonly ChatMessage[]): Message[] {
  const recovered: Message[] = [];

  for (const message of unsaved) {
    if (message.role === "user") {
      const prompt = userText(message);
      const attachments = message.attachments?.length ? message.attachments : undefined;
      const mentions = message.mentions?.length ? message.mentions : undefined;

      if (attachments || mentions) {
        const metadata: Record<string, JsonValue> = { prompt };

        if (attachments) metadata.attachments = attachments.map((file) => ({ ...file }));

        if (mentions) metadata.mentions = mentions.map((mention) => ({ ...mention }));

        recovered.push({ role: "user", content: prompt, metadata });
      } else {
        recovered.push({ role: "user", content: prompt });
      }

      continue;
    }

    const text = assistantText(message);

    if (text) recovered.push({ role: "assistant", content: text });
  }

  return recovered;
}
