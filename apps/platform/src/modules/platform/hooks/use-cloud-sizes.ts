import { useState } from "react";

import { toast } from "@aven/ui/toast";
import { useRequest } from "@/hooks/use-request";
import { api, attempt, postJson } from "@/lib/api";

import type { CloudMachineSizeCatalog } from "../types";

export function useCloudSizes(enabled = true) {
  const [saved, setSaved] = useState<CloudMachineSizeCatalog | null>(null);
  const [revision, setRevision] = useState(0);
  const answer = useRequest<CloudMachineSizeCatalog>(enabled ? "/platform/cloud/sizes" : null);
  const current = saved ?? answer?.data ?? null;

  async function save(catalog: CloudMachineSizeCatalog) {
    const next = await attempt("Could not save machine sizes", () =>
      postJson<CloudMachineSizeCatalog>("/platform/cloud/sizes", catalog, "PUT"),
    );

    if (!next) return false;

    toast.add({ title: "Machine sizes saved", type: "success" });
    setSaved(next);
    setRevision((value) => value + 1);
    return true;
  }

  async function reset() {
    const next = await attempt("Could not reset machine sizes", () =>
      api<CloudMachineSizeCatalog>("/platform/cloud/sizes", { method: "DELETE" }),
    );

    if (!next) return false;

    toast.add({ title: "Machine sizes reset to defaults", type: "success" });
    setSaved(next);
    setRevision((value) => value + 1);
    return true;
  }

  return { catalog: current, revision, failed: answer?.error ?? null, save, reset };
}
