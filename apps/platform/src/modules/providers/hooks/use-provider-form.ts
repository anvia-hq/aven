import { bedrockBaseUrl, vertexBaseUrl } from "@aven/protocol/providers";
import type { CustomModelSpec, CustomWireProtocol } from "@aven/protocol/types";
import { useEffect, useRef, useState, type FormEvent } from "react";

import {
  isSubscription,
  PROVIDER_LABELS,
  type CompatiblePreset,
  type Provider,
  type ProviderKind,
} from "../types";
import { useProviders } from "./use-providers";

export function useProviderForm(
  kind: ProviderKind,
  provider: Provider | undefined,
  onDone: () => void,
  preset?: CompatiblePreset,
) {
  const [submitting, setSubmitting] = useState(false);
  const [wireProtocol, setWireProtocol] = useState<CustomWireProtocol>(
    provider?.wireProtocol ?? "openai-chat",
  );
  const [catalogVendor, setCatalogVendor] = useState(provider?.catalogVendor ?? "");
  const [customModels, setCustomModels] = useState<CustomModelSpec[]>(provider?.customModels ?? []);
  const formRef = useRef<HTMLFormElement>(null);

  useEffect(() => {
    setWireProtocol(provider?.wireProtocol ?? "openai-chat");
    setCatalogVendor(provider?.catalogVendor ?? "");
    setCustomModels(provider?.customModels ?? []);
  }, [provider?.id, provider?.wireProtocol, provider?.catalogVendor, provider?.customModels]);

  const { create, update } = useProviders();
  const compatible = kind === "openai-compatible";
  const azure = kind === "azure";
  const bedrock = kind === "bedrock";
  const vertex = kind === "vertex";
  const subscription = isSubscription({ kind });

  const readTrimmedField = (name: string) =>
    String(new FormData(formRef.current ?? undefined).get(name) ?? "").trim() || undefined;

  function readBaseUrl() {
    if (bedrock) {
      const region = readTrimmedField("region");
      return region ? bedrockBaseUrl(region) : undefined;
    }

    if (vertex) {
      const project = readTrimmedField("project");
      const location = readTrimmedField("location");
      return project && location ? vertexBaseUrl(project, location) : undefined;
    }

    if (preset) return preset.baseUrl;

    return compatible || azure ? readTrimmedField("baseUrl") : undefined;
  }

  function reset() {
    formRef.current?.reset();
    setWireProtocol(provider?.wireProtocol ?? "openai-chat");
    setCatalogVendor(provider?.catalogVendor ?? "");
    setCustomModels(provider?.customModels ?? []);
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setSubmitting(true);
    const name =
      readTrimmedField("name") ?? provider?.name ?? preset?.name ?? PROVIDER_LABELS[kind];
    const baseUrl = readBaseUrl();
    const apiKey = readTrimmedField("apiKey");
    const trimmedVendor = catalogVendor.trim();
    const cleanedCustom = customModels.filter((item) => item.id.trim() !== "");
    let done: boolean;

    if (provider) {
      const patch: Parameters<typeof update>[1] = {
        name,
        apiKey,
        baseUrl,
      };

      if (compatible) {
        patch.wireProtocol = wireProtocol;
        patch.catalogVendor = trimmedVendor || null;
        patch.customModels = cleanedCustom.length > 0 ? cleanedCustom : null;
      }

      done = await update(provider, patch);
    } else {
      const input: Parameters<typeof create>[0] = {
        kind,
        name,
        apiKey,
        baseUrl,
      };

      if (compatible) {
        input.wireProtocol = wireProtocol;
        input.catalogVendor = trimmedVendor || undefined;
        input.customModels = cleanedCustom.length > 0 ? cleanedCustom : undefined;
      }

      done = await create(input);
    }

    setSubmitting(false);

    if (done) {
      reset();
      onDone();
    }
  }

  return {
    formRef,
    compatible,
    azure,
    bedrock,
    vertex,
    subscription,
    wireProtocol,
    catalogVendor,
    customModels,
    submitting,
    changeWireProtocol: setWireProtocol,
    changeCatalogVendor: setCatalogVendor,
    changeCustomModels: setCustomModels,
    reset,
    submit,
  };
}
