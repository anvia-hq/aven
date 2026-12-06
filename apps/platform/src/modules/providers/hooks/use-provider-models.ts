import { useAtom, useAtomValue } from "jotai";
import { useEffect, useRef, useState } from "react";

import { api } from "@/lib/api";

import { providerModelsAtom, providerModelsEpochAtom } from "../atoms/provider-models-atom";

export function useProvidersModels(providerIds: string[]) {
  const [cache, setCache] = useAtom(providerModelsAtom);
  const epoch = useAtomValue(providerModelsEpochAtom);
  const epochRef = useRef(epoch);
  epochRef.current = epoch;
  const [failed, setFailed] = useState<string[]>([]);
  const inFlight = useRef(new Set<string>());
  const key = providerIds.join(",");

  useEffect(() => {
    setFailed([]);
  }, [key, epoch]);

  useEffect(() => {
    for (const id of key ? key.split(",") : []) {
      const flightKey = `${epoch}:${id}`;

      if (cache[id] || failed.includes(id) || inFlight.current.has(flightKey)) continue;

      inFlight.current.add(flightKey);
      api<(typeof cache)[string]>(`/providers/${id}/models`)
        .then(
          (result) => {
            if (epochRef.current !== epoch) return;

            setCache((all) => ({ ...all, [id]: result }));
          },
          () => {
            if (epochRef.current !== epoch) return;

            setFailed((ids) => (ids.includes(id) ? ids : [...ids, id]));
          },
        )
        .finally(() => {
          inFlight.current.delete(flightKey);
        });
    }
  }, [key, epoch, cache, failed, setCache]);

  return {
    byProvider: cache,
    loading: providerIds.some((id) => !cache[id] && !failed.includes(id)),
  };
}
