import { carriesToolImages } from "@aven/agents/model";
import { isModelApi, providerNeedsKey } from "@aven/protocol/providers";

import { UnavailableError, UnprocessableError } from "@aven/server-kit/errors";
import { hasBaseUrl } from "./credentials";
import { readKey } from "./crypto";
import { defaultModelId } from "./default-model";
import { modelCatalog } from "./model-catalog";
import { compatibleModelFacts } from "./model-facts";
import { effortsFor } from "./model-list";
import { providersService } from "./service";
import type { ModelSelection } from "./types";
import type { ModelConfig } from "@aven/agents/types";
import type { ProviderRow } from "@aven/db/schema/types";
import type { ModelApi, Provider } from "@aven/protocol/types";

export const ENV_KEYS: Partial<Record<Provider, string>> = {
  anthropic: "ANTHROPIC_API_KEY",
  openai: "OPENAI_API_KEY",
  gemini: "GEMINI_API_KEY",
};

export class ModelUnavailableError extends UnavailableError {}

const ENV_DEFAULT_CONTEXT_WINDOW: Record<"openai" | "anthropic" | "gemini", number> = {
  anthropic: 200_000,
  openai: 128_000,
  gemini: 1_000_000,
};

export function environmentModel(): ModelConfig {
  const provider = (process.env.AGENT_PROVIDER ?? "anthropic") as Provider;

  if (provider !== "openai" && provider !== "anthropic" && provider !== "gemini") {
    throw new ModelUnavailableError(
      `AGENT_PROVIDER must be "openai", "anthropic" or "gemini", got "${provider}"`,
    );
  }

  const envKey = ENV_KEYS[provider];
  const modelId = process.env.AGENT_MODEL || undefined;
  return {
    provider,
    modelId,
    apiKey: envKey ? process.env[envKey] : undefined,
    contextWindow: ENV_DEFAULT_CONTEXT_WINDOW[provider],
    seesToolImages: carriesToolImages({ provider, modelId }),
  };
}

export class InvalidSelectionError extends UnprocessableError {}

function kindOf(row: ProviderRow): ModelApi {
  if (!isModelApi(row.kind))
    throw new InvalidSelectionError(`${row.name} is a subscription; the agent it hosts runs it`);

  return row.kind;
}

type ProviderKind = ModelConfig["provider"];

export async function resolveModel(
  userId: string,
  selection: ModelSelection = {},
): Promise<ModelConfig | null> {
  const row = await providersService.forNativeRun(userId, selection.providerId);

  if (!row) return noProvider(selection);

  if (providerNeedsKey(row.kind) && !row.apiKeyEncrypted) {
    throw new InvalidSelectionError(
      `${row.name} has no API key yet; add it in Settings > Providers, or ask your bot for the key card`,
    );
  }

  const chosenModel = selection.modelId ?? row.modelId ?? row.allowedModels?.[0] ?? undefined;

  if (!chosenModel && hasBaseUrl(row.kind)) {
    throw new InvalidSelectionError(
      `${row.name} has no model selected; choose a default model in Settings > Model`,
    );
  }

  if (row.allowedModels && row.allowedModels.length > 0) {
    if (!chosenModel || !row.allowedModels.includes(chosenModel)) {
      throw new InvalidSelectionError(
        `${chosenModel ?? "That model"} is not enabled on ${row.name}`,
      );
    }
  }

  const customSpec =
    row.kind === "openai-compatible"
      ? (row.customModels?.find((item) => item.id === chosenModel) ?? null)
      : null;
  const wireProtocol =
    row.kind === "openai-compatible"
      ? (customSpec?.wireProtocol ?? row.wireProtocol ?? undefined)
      : undefined;

  const config: ModelConfig = {
    provider: kindOf(row),
    modelId: chosenModel,
    baseUrl: row.baseUrl ?? undefined,
    apiKey: readKey(row),
  };

  if (wireProtocol) config.wireProtocol = wireProtocol;

  if (wireProtocol === "openai-responses") config.modelApi = "responses";

  if (selection.modelId) await assertRunnable(config.provider, selection.modelId);

  const compatibleSource =
    config.provider === "openai-compatible" && config.baseUrl
      ? {
          kind: config.provider,
          baseUrl: config.baseUrl,
          apiKey: config.apiKey,
          catalogVendor: row.catalogVendor,
          customModels: row.customModels,
        }
      : null;

  const inheritedEffort =
    !selection.reasoningEffort && (!selection.modelId || selection.modelId === row.modelId)
      ? (row.reasoningEffort ?? undefined)
      : undefined;

  if (selection.reasoningEffort) {
    await applyEffort(config, selection.reasoningEffort, row.catalogVendor, row.customModels, true);
  } else if (inheritedEffort) {
    await applyEffort(config, inheritedEffort, row.catalogVendor, row.customModels, false);
  }

  const modelId = config.modelId ?? defaultModelId(config.provider);
  const compatibleFacts =
    compatibleSource && modelId ? await compatibleModelFacts(compatibleSource, modelId) : null;

  config.contextWindow =
    (compatibleFacts ? compatibleFacts.contextWindow : await contextWindowOf(config)) ?? undefined;
  const maxOutputTokens = compatibleFacts
    ? compatibleFacts.maxOutputTokens
    : await maxOutputTokensOf(config);

  if (maxOutputTokens) config.maxOutputTokens = maxOutputTokens;

  const supportsImages =
    compatibleFacts !== null
      ? (compatibleFacts.supportsImages ?? true)
      : modelId === undefined || (await modelCatalog.seesImages(config.provider, modelId));

  if (!supportsImages) config.seesImages = false;

  config.seesToolImages = carriesToolImages(config) && supportsImages;
  return config;
}

export async function assertSeesImages(config: ModelConfig | null) {
  if (!config) return;

  const modelId = config.modelId ?? defaultModelId(config.provider);

  if (
    modelId &&
    (config.seesImages === false || !(await modelCatalog.seesImages(config.provider, modelId)))
  ) {
    throw new InvalidSelectionError(`${modelId} does not take images; choose a model that does`);
  }
}

function noProvider(selection: ModelSelection) {
  if (selection.providerId) throw new InvalidSelectionError("Provider not found");

  if (selection.modelId || selection.reasoningEffort) {
    throw new InvalidSelectionError("Add a provider to choose a model");
  }

  return null;
}

async function assertRunnable(kind: ProviderKind, modelId: string) {
  if (!(await modelCatalog.canRun(kind, modelId))) {
    throw new InvalidSelectionError(`${modelId} cannot be used to run the agent`);
  }
}

async function contextWindowOf(config: ModelConfig) {
  const modelId = config.modelId ?? defaultModelId(config.provider);

  if (!modelId) return null;

  return modelCatalog.contextWindow(config.provider, modelId);
}

async function maxOutputTokensOf(config: ModelConfig) {
  const modelId = config.modelId ?? defaultModelId(config.provider);

  if (!modelId) return null;

  return modelCatalog.maxOutputTokens(config.provider, modelId);
}

async function applyEffort(
  config: ModelConfig,
  reasoningEffort: string,
  catalogVendor?: string | null,
  customModels?: ProviderRow["customModels"],
  strict = true,
) {
  const { controls, effortLevels } = await effortsFor(
    {
      kind: config.provider,
      baseUrl: config.baseUrl,
      apiKey: config.apiKey,
      wireProtocol: config.wireProtocol,
      catalogVendor,
      customModels,
    },
    config.modelId,
  );

  if (!controls?.options.includes(reasoningEffort)) {
    if (!strict) return;

    throw new InvalidSelectionError(
      `This model does not support the "${reasoningEffort}" reasoning effort`,
    );
  }

  config.reasoningEffort = reasoningEffort;
  config.effortLevels = effortLevels;
}
