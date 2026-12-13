import type { JsonObject, JsonValue } from "@anvia/core";
import type { ToolPart, ToolUiPayload } from "@aven/protocol/types";

export type GenerativeUiHost = {
  canInteract: boolean;
  activeFormToolCallId?: string;
  toolOutputs?: ReadonlyMap<string, JsonValue>;
  onSendMessage?: (prompt: string) => void | Promise<unknown>;
  onRespondForm?: (values: Record<string, JsonValue>, data: JsonObject) => void | Promise<unknown>;
  onDeclineForm?: () => void | Promise<unknown>;
  onOpenFile?: (path: string) => void;
  onOpenChanges?: () => void;
  onOpenPort?: (port: number, path?: string) => void;
};

export type GenerativeUiViewProps = {
  toolCallId: string;
  ui: ToolUiPayload;
  status: ToolPart["status"];
  output?: string;
  compact?: boolean;
};
