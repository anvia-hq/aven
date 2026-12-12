import { gatewayModel } from "./gateway-info";
import { modelCatalog } from "./model-catalog";
import type { GatewayModel, ModelFacts } from "./types";
import type { CustomModelSpec } from "@aven/protocol/types";

function resolveEfforts(
  custom: CustomModelSpec | null,
  gateway: GatewayModel | null,
  vendor: ModelFacts | null,
  byName: ModelFacts | null,
) {
  if (custom && custom.effortLevels !== undefined) {
    return { effortLevels: custom.effortLevels, defaultEffort: custom.defaultEffort ?? null };
  }

  if (gateway?.effortKnown) {
    return { effortLevels: gateway.effortLevels, defaultEffort: gateway.defaultEffort };
  }

  if (vendor && vendor.effortLevels !== null) {
    return { effortLevels: vendor.effortLevels, defaultEffort: vendor.defaultEffort };
  }

  return {
    effortLevels: byName?.effortLevels ?? null,
    defaultEffort: byName?.defaultEffort ?? null,
  };
}

export function mergeModelFacts(
  custom: CustomModelSpec | null,
  gateway: GatewayModel | null,
  vendor: ModelFacts | null,
  byName: ModelFacts | null = null,
): ModelFacts {
  const { effortLevels, defaultEffort } = resolveEfforts(custom, gateway, vendor, byName);
  const maxOutputTokens =
    custom?.maxOutputTokens ??
    gateway?.maxOutputTokens ??
    vendor?.maxOutputTokens ??
    byName?.maxOutputTokens ??
    null;

  const facts: ModelFacts = {
    effortLevels,
    defaultEffort,
    contextWindow:
      custom?.contextWindow ??
      gateway?.contextWindow ??
      vendor?.contextWindow ??
      byName?.contextWindow ??
      null,
    label: custom?.label ?? gateway?.label ?? vendor?.label ?? byName?.label ?? null,
    supportsImages:
      custom?.supportsImages ??
      gateway?.supportsImages ??
      vendor?.supportsImages ??
      byName?.supportsImages ??
      null,
  };

  if (maxOutputTokens !== null) facts.maxOutputTokens = maxOutputTokens;

  return facts;
}

export async function compatibleModelFacts(
  source: {
    kind: "openai-compatible";
    baseUrl: string;
    apiKey?: string;
    catalogVendor?: string | null;
    customModels?: readonly CustomModelSpec[] | null;
  },
  modelId: string,
): Promise<ModelFacts> {
  const custom = source.customModels?.find((item) => item.id === modelId) ?? null;
  const gateway = await gatewayModel(source.baseUrl, source.apiKey, modelId);
  const vendorKey = source.catalogVendor ?? (await modelCatalog.vendorForUrl(source.baseUrl));
  const vendor = vendorKey ? await modelCatalog.vendorModel(vendorKey, modelId) : null;
  const byName = await modelCatalog.modelByName(modelId);

  return mergeModelFacts(custom, gateway, vendor, byName);
}
