import { isSubscriptionProvider } from "@aven/protocol/providers";
import type {
  AgentBackendKind,
  CompatibleVendorId,
  CustomModelSpec,
  CustomWireProtocol,
  Provider as WireProvider,
} from "@aven/protocol/types";

export type ProviderKind = WireProvider;

export const PROVIDER_LABELS: Record<ProviderKind, string> = {
  openai: "OpenAI",
  anthropic: "Anthropic",
  gemini: "Google Gemini",
  bedrock: "Amazon Bedrock",
  vertex: "Google Vertex AI",
  azure: "Azure OpenAI",
  "openai-compatible": "OpenAI-compatible",
  "claude-subscription": "Claude subscription",
  "codex-subscription": "Codex subscription",
};

export const PROVIDER_DESCRIPTIONS: Record<ProviderKind, string> = {
  openai: "GPT models through the OpenAI API.",
  anthropic: "Claude models through the Anthropic API.",
  gemini: "Gemini models through the Google AI Studio API.",
  bedrock: "Models served by Amazon Bedrock, with a Bedrock API key.",
  vertex: "Gemini and other models in a Google Cloud project, through a service account.",
  azure: "Models you have deployed in an Azure OpenAI resource.",
  "openai-compatible": "Any server that speaks the OpenAI API, such as Ollama or vLLM.",
  "claude-subscription":
    "Claude Pro or Max, through the Claude Agent SDK, with a setup token from claude setup-token.",
  "codex-subscription":
    "GPT models on the Codex SDK, on your ChatGPT subscription, instead of Aven's own agent.",
};

export type Provider = {
  id: string;
  kind: ProviderKind;
  backend: AgentBackendKind;
  name: string;
  baseUrl: string | null;
  modelId: string | null;
  wireProtocol: CustomWireProtocol | null;
  catalogVendor: string | null;
  customModels: CustomModelSpec[] | null;
  hasKey: boolean;
  keyHint: string | null;
  isDefault: boolean;
  managed?: boolean;
  createdAt: string;
};

export type ModelChoice = { provider: Provider; modelId: string; label: string };

export const isSubscription = (provider: { kind: ProviderKind }) =>
  isSubscriptionProvider(provider.kind);

export type ProviderPatch = {
  name?: string;
  apiKey?: string;
  baseUrl?: string;
  modelId?: string | null;
  wireProtocol?: CustomWireProtocol | null;
  catalogVendor?: string | null;
  customModels?: CustomModelSpec[] | null;
};

export type NewProvider = {
  kind: ProviderKind;
  name: string;
  apiKey?: string;
  baseUrl?: string;
  modelId?: string;
  wireProtocol?: CustomWireProtocol;
  catalogVendor?: string;
  customModels?: CustomModelSpec[];
};

type ModelEfforts = { options: string[]; defaultValue: string | null };

export type ProviderModels = {
  models: string[];
  efforts: Record<string, ModelEfforts>;
  labels?: Record<string, string>;
  contextWindows?: Record<string, number>;
};

export type ListedModels = {
  models: string[];
  labels?: Record<string, string>;
  contextWindows?: Record<string, number>;
};

export type CompatiblePreset = {
  id: CompatibleVendorId;
  name: string;
  description: string;
  baseUrl: string;
  needsKey: boolean;
  keyPlaceholder: string;
};

export type ModelsState = {
  status: "idle" | "loading" | "ready" | "error";
  models: string[] | null;
  labels?: Record<string, string>;
  contextWindows?: Record<string, number>;
  error?: string;
};

export type CodexDeviceCode = {
  deviceAuthId: string;
  userCode: string;
  verificationUrl: string;
  intervalSeconds: number;
  expiresAt: string | null;
};

export type CodexSignInState =
  | { status: "idle" }
  | { status: "starting" }
  | { status: "waiting"; code: CodexDeviceCode }
  | { status: "failed"; error: string };
