import type { ListedModels, ModelChoice, Provider } from "../types";
import { useProvidersModels } from "./use-provider-models";
import { useProviders } from "./use-providers";

export function buildModelChoices(
  providers: Provider[],
  byProvider: Record<string, ListedModels | undefined>,
): ModelChoice[] {
  return providers.flatMap((item) => {
    const custom = item.customModels ?? [];
    const listed = byProvider[item.id]?.models ?? [];
    return [...new Set([item.modelId, ...custom.map((spec) => spec.id), ...listed])].flatMap(
      (id) =>
        id
          ? [
              {
                provider: item,
                modelId: id,
                label:
                  byProvider[item.id]?.labels?.[id] ??
                  custom.find((spec) => spec.id === id)?.label ??
                  id,
              },
            ]
          : [],
    );
  });
}

export function modelLabelOf(
  providers: Provider[],
  byProvider: Record<string, ListedModels | undefined>,
  providerId: string | undefined,
  modelId: string,
): string {
  if (!providerId) return modelId;

  return (
    byProvider[providerId]?.labels?.[modelId] ??
    providers
      .find((item) => item.id === providerId)
      ?.customModels?.find((spec) => spec.id === modelId)?.label ??
    modelId
  );
}

export function useModelChoices() {
  const { providers, loaded } = useProviders();
  const { byProvider, loading } = useProvidersModels(providers.map((item) => item.id));

  const choices = buildModelChoices(providers, byProvider);
  const labelOf = (providerId: string | undefined, modelId: string) =>
    modelLabelOf(providers, byProvider, providerId, modelId);

  return { providers, loaded, byProvider, choices, loading, labelOf };
}
