import { bedrockBaseUrl, vertexBaseUrl } from "@aven/protocol/providers";
import type { CustomModelSpec, CustomWireProtocol } from "@aven/protocol/types";
import { useEffect, useRef, useState, type FormEvent } from "react";

import { errorMessage } from "@/lib/api";

import {
  isSubscription,
  PROVIDER_LABELS,
  type CompatiblePreset,
  type ListedModels,
  type ModelsState,
  type Provider,
  type ProviderKind,
} from "../types";
import { useProviders } from "./use-providers";

const SOURCE_FIELDS = new Set(["apiKey", "baseUrl", "region", "project", "location"]);
const AUTO_LOAD_DELAY_MS = 600;

export function useProviderForm(
  kind: ProviderKind,
  provider: Provider | undefined,
  onDone: () => void,
  preset?: CompatiblePreset,
) {
  const [submitting, setSubmitting] = useState(false);
  const [modelsState, setModelsState] = useState<ModelsState>({ status: "idle", models: null });
  const [modelId, setModelId] = useState(provider?.modelId ?? "");
  const [wireProtocol, setWireProtocol] = useState<CustomWireProtocol>(
    provider?.wireProtocol ?? "openai-chat",
  );
  const [catalogVendor, setCatalogVendor] = useState(provider?.catalogVendor ?? "");
  const [customModels, setCustomModels] = useState<CustomModelSpec[]>(provider?.customModels ?? []);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const latest = useRef(0);
  const serverModelsRef = useRef<string[]>([]);
  const formRef = useRef<HTMLFormElement>(null);

  useEffect(() => {
    setModelId(provider?.modelId ?? "");
    setWireProtocol(provider?.wireProtocol ?? "openai-chat");
    setCatalogVendor(provider?.catalogVendor ?? "");
    setCustomModels(provider?.customModels ?? []);
  }, [
    provider?.id,
    provider?.modelId,
    provider?.wireProtocol,
    provider?.catalogVendor,
    provider?.customModels,
  ]);

  useEffect(
    () => () => {
      clearTimeout(timer.current);
      latest.current += 1;
    },
    [],
  );
  const { create, update, listModels, listSavedModels } = useProviders();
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

  function reset(nextModelId = provider?.modelId ?? "") {
    clearTimeout(timer.current);
    latest.current += 1;
    serverModelsRef.current = [];
    formRef.current?.reset();
    setModelsState({ status: "idle", models: null });
    setModelId(nextModelId);
    setWireProtocol(provider?.wireProtocol ?? "openai-chat");
    setCatalogVendor(provider?.catalogVendor ?? "");
    setCustomModels(provider?.customModels ?? []);
  }

  function applyModels(listed: ListedModels, custom: CustomModelSpec[] = customModels) {
    serverModelsRef.current = listed.models;
    const customIds = custom.flatMap((item) => {
      const id = item.id.trim();
      return id ? [id] : [];
    });
    const list = [...new Set([provider?.modelId ?? "", ...customIds, ...listed.models])]
      .filter(Boolean)
      .sort();
    setModelsState({
      status: list.length ? "ready" : "error",
      models: list,
      labels: listed.labels,
      contextWindows: listed.contextWindows,
      error: list.length ? undefined : "No models found",
    });
    setModelId((current) => (list.includes(current) ? current : (list[0] ?? "")));
  }

  async function loadModels(overrides?: {
    wireProtocol?: CustomWireProtocol;
    catalogVendor?: string;
    customModels?: CustomModelSpec[];
  }) {
    const apiKey = readTrimmedField("apiKey");
    const baseUrl = readBaseUrl();
    const activeProtocol = overrides?.wireProtocol ?? wireProtocol;
    const activeVendor = (overrides?.catalogVendor ?? catalogVendor).trim() || undefined;
    const activeCustom = overrides?.customModels ?? customModels;

    if (provider !== undefined && !apiKey && provider.hasKey && overrides !== undefined) {
      return;
    }

    const saved =
      provider !== undefined &&
      !apiKey &&
      overrides === undefined &&
      activeProtocol === (provider.wireProtocol ?? "openai-chat") &&
      (activeVendor ?? null) === provider.catalogVendor;
    const keyless = compatible && preset?.needsKey !== true;
    const ready =
      subscription ||
      saved ||
      ((apiKey || keyless) && (baseUrl || !(compatible || azure || bedrock || vertex)));

    if (!ready) {
      latest.current += 1;
      setModelsState({ status: "idle", models: null });
      return;
    }

    const request = ++latest.current;
    setModelsState((current) => ({ ...current, status: "loading", error: undefined }));
    try {
      const listed =
        saved && provider
          ? await listSavedModels(provider)
          : await listModels({
              kind,
              apiKey,
              baseUrl,
              wireProtocol: compatible ? activeProtocol : undefined,
              catalogVendor: compatible ? activeVendor : undefined,
              customModels: compatible && activeCustom.length > 0 ? activeCustom : undefined,
            });

      if (request !== latest.current) return;

      applyModels(listed, activeCustom);
    } catch (failure) {
      if (request !== latest.current) return;

      if (compatible && activeCustom.length > 0) {
        applyModels({ models: [] }, activeCustom);
        return;
      }

      const refused = /answered (401|403)\b/.test(errorMessage(failure));

      if (!apiKey && !saved && refused) {
        setModelsState({ status: "idle", models: null });
        return;
      }

      setModelsState((current) => ({ ...current, status: "error", error: errorMessage(failure) }));
    }
  }

  function scheduleLoad(event: FormEvent<HTMLFormElement>) {
    const name = (event.target as HTMLInputElement).name;

    if (!SOURCE_FIELDS.has(name)) return;

    clearTimeout(timer.current);
    timer.current = setTimeout(() => void loadModels(), AUTO_LOAD_DELAY_MS);
  }

  function changeWireProtocol(next: CustomWireProtocol) {
    setWireProtocol(next);
    clearTimeout(timer.current);
    timer.current = setTimeout(() => void loadModels({ wireProtocol: next }), 0);
  }

  function changeCatalogVendor(next: string) {
    setCatalogVendor(next);
    clearTimeout(timer.current);
    timer.current = setTimeout(() => void loadModels({ catalogVendor: next }), AUTO_LOAD_DELAY_MS);
  }

  function changeCustomModels(next: CustomModelSpec[]) {
    const previous = customModels;
    setCustomModels(next);
    const customIds = next.flatMap((item) => {
      const id = item.id.trim();
      return id ? [id] : [];
    });
    const merged = [...new Set([provider?.modelId ?? "", ...serverModelsRef.current, ...customIds])]
      .filter(Boolean)
      .sort();
    setModelsState((current) => {
      let nextStatus = current.status;

      if (merged.length > 0) nextStatus = "ready";
      else if (current.status === "ready") nextStatus = "idle";

      return {
        ...current,
        status: nextStatus,
        models: merged.length > 0 ? merged : null,
        error: merged.length > 0 ? undefined : current.error,
      };
    });

    const renamedIndex = previous.findIndex((item) => item.id.trim() === modelId);

    if (renamedIndex >= 0 && next[renamedIndex]) {
      const nextId = next[renamedIndex].id.trim();

      if (nextId !== modelId) setModelId(nextId);
    } else if (!modelId && customIds[0]) {
      setModelId(customIds[0]);
    } else if (modelId && !merged.includes(modelId)) {
      setModelId(merged[0] ?? "");
    }
  }

  function loadOnOpen(open: boolean) {
    if (!open) return;

    timer.current = setTimeout(() => void loadModels(), 0);
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setSubmitting(true);
    const chosenModel = modelId || undefined;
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
        modelId: chosenModel ?? null,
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
        modelId: chosenModel,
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
      reset(provider ? (chosenModel ?? "") : "");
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
    modelsState,
    modelId,
    wireProtocol,
    catalogVendor,
    customModels,
    submitting,
    selectModel: setModelId,
    changeWireProtocol,
    changeCatalogVendor,
    changeCustomModels,
    applyModels,
    scheduleLoad,
    loadOnOpen,
    reset,
    submit,
  };
}
