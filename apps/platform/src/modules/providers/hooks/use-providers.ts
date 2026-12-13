import { getDefaultStore, useAtom } from "jotai";
import { useEffect } from "react";

import { toast } from "@aven/ui/toast";
import { api, attempt, postJson } from "@/lib/api";
import { createListStore } from "@/lib/list-store";

import { providerModelsAtom } from "../atoms/provider-models-atom";
import { providersAtom } from "../atoms/providers-atom";
import type { NewProvider, Provider, ProviderPatch } from "../types";

const providersStore = createListStore<Provider>({
  path: "/providers",
  atom: providersAtom,
  label: "providers",
});

export function resetProviders() {
  providersStore.reset();
  getDefaultStore().set(providerModelsAtom, {});
}

export function refreshProviders() {
  if (getDefaultStore().get(providersAtom) !== null) void providersStore.refresh();
}

export function useProviders() {
  const [providers] = useAtom(providersAtom);
  const { refresh } = providersStore;

  useEffect(() => {
    if (providers === null) void refresh();
  }, [providers, refresh]);

  async function change(failureTitle: string, request: () => Promise<unknown>) {
    const changed = await attempt(failureTitle, async () => {
      await request();
      return true;
    });

    if (!changed) return false;

    await refresh();
    return true;
  }

  async function create(input: NewProvider) {
    const created = await change("Could not add provider", () =>
      postJson<Provider>("/providers", input),
    );

    if (created) toast.add({ title: "Provider added", description: input.name, type: "success" });

    return created;
  }

  async function update(provider: Provider, patch: ProviderPatch) {
    const updated = await change("Could not update provider", () =>
      postJson<Provider>(`/providers/${provider.id}`, patch, "PATCH"),
    );

    if (updated) {
      getDefaultStore().set(providerModelsAtom, (all) => {
        if (!(provider.id in all)) return all;

        const next = { ...all };
        delete next[provider.id];
        return next;
      });
      toast.add({ title: "Provider updated", description: provider.name, type: "success" });
    }

    return updated;
  }

  async function setDefaultModel(provider: Provider, modelId: string, label?: string) {
    const updated = await change("Could not update default model", () =>
      postJson<Provider>(`/providers/${provider.id}`, { isDefault: true, modelId }, "PATCH"),
    );

    if (updated) {
      toast.add({
        title: "Default model updated",
        description: label ?? modelId,
        type: "success",
      });
    }

    return updated;
  }

  async function setDefaultEffort(provider: Provider, reasoningEffort: string) {
    return change("Could not update reasoning effort", () =>
      postJson<Provider>(`/providers/${provider.id}`, { reasoningEffort }, "PATCH"),
    );
  }

  async function remove(provider: Provider) {
    const removed = await change("Could not remove provider", () =>
      api<{ ok: true }>(`/providers/${provider.id}`, { method: "DELETE" }),
    );

    if (removed) toast.add({ title: "Provider removed", description: provider.name });
  }

  return {
    providers: providers ?? [],
    loaded: providers !== null,
    refresh,
    create,
    update,
    setDefaultModel,
    setDefaultEffort,
    remove,
  };
}
