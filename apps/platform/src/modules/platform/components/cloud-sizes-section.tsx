import { IconPlus, IconStar, IconStarFilled, IconTrash } from "@tabler/icons-react";
import { useState } from "react";

import { ActionTooltip } from "@/components/action-tooltip";
import { CLOUD_MACHINE_SIZE_ID, DEFAULT_SANDBOX_DISK_GB } from "@aven/protocol/runtimes";
import { Button } from "@aven/ui/button";
import { Form } from "@aven/ui/form";
import { Input } from "@aven/ui/input";
import { Label } from "@aven/ui/label";
import { SettingsSection } from "@aven/ui/settings-section";

import { useCloudSizes } from "../hooks/use-cloud-sizes";
import type { CloudMachineSize, CloudMachineSizeCatalog } from "../types";

type SizeDraft = {
  key: string;
  id: string;
  label: string;
  vcpus: string;
  memoryGb: string;
  diskGb: string;
};

type FormProps = {
  current: CloudMachineSizeCatalog;
  onSave: (catalog: CloudMachineSizeCatalog) => Promise<boolean>;
  onReset: () => Promise<boolean>;
};

type ValidationResult =
  | { ok: true; catalog: CloudMachineSizeCatalog }
  | { ok: false; message: string };

function toDrafts(sizes: CloudMachineSize[]): SizeDraft[] {
  return sizes.map((size, index) => ({
    key: `${size.id}-${index}`,
    id: size.id,
    label: size.label,
    vcpus: String(size.vcpus),
    memoryGb: String(size.memoryGb),
    diskGb: String(size.diskGb),
  }));
}

function positiveInt(text: string, max: number) {
  const value = Number(text);
  return Number.isInteger(value) && value >= 1 && value <= max ? value : null;
}

function nextCustomId(drafts: SizeDraft[]) {
  const taken = new Set(drafts.map((entry) => entry.id.trim()));

  for (let i = 1; i <= 100; i += 1) {
    const candidate = `custom-${i}`;

    if (!taken.has(candidate)) return candidate;
  }

  return `custom-${Date.now()}`;
}

function validateCatalog(drafts: SizeDraft[], defaultKey: string): ValidationResult {
  if (drafts.length === 0 || drafts.length > 20) {
    return { ok: false, message: "Configure between 1 and 20 machine sizes." };
  }

  const seen = new Set<string>();
  const sizes: CloudMachineSize[] = [];
  let defaultSizeId = "";

  for (const draft of drafts) {
    const id = draft.id.trim();
    const label = draft.label.trim();
    const vcpus = positiveInt(draft.vcpus, 128);
    const memoryGb = positiveInt(draft.memoryGb, 512);
    const diskGb = positiveInt(draft.diskGb, 2048);

    if (!CLOUD_MACHINE_SIZE_ID.test(id)) {
      return {
        ok: false,
        message: "Each size ID must use lowercase letters, numbers, or hyphens (1–32 chars).",
      };
    }

    if (seen.has(id)) {
      return { ok: false, message: `Duplicate size ID "${id}".` };
    }

    if (!label || label.length > 60) {
      return { ok: false, message: `Label for "${id}" must be 1–60 characters.` };
    }

    if (vcpus === null) {
      return { ok: false, message: `vCPU for "${label}" must be a whole number (1–128).` };
    }

    if (memoryGb === null) {
      return { ok: false, message: `RAM for "${label}" must be a whole number in GB (1–512).` };
    }

    if (diskGb === null) {
      return { ok: false, message: `Disk for "${label}" must be a whole number in GB (1–2048).` };
    }

    seen.add(id);
    sizes.push({ id, label, vcpus, memoryGb, diskGb });

    if (draft.key === defaultKey) defaultSizeId = id;
  }

  if (!defaultSizeId) {
    return { ok: false, message: "Choose one default machine size." };
  }

  return { ok: true, catalog: { defaultSizeId, sizes } };
}

function SizesForm({ current, onSave, onReset }: FormProps) {
  const initialDrafts = toDrafts(current.sizes);
  const initialDefault =
    initialDrafts.find((entry) => entry.id === current.defaultSizeId)?.key ??
    initialDrafts[0]?.key ??
    "";
  const [drafts, setDrafts] = useState<SizeDraft[]>(initialDrafts);
  const [defaultKey, setDefaultKey] = useState<string>(initialDefault);
  const [busy, setBusy] = useState(false);

  const validation = validateCatalog(drafts, defaultKey);

  function updateRow(key: string, patch: Partial<Omit<SizeDraft, "key">>) {
    setDrafts((list) => list.map((entry) => (entry.key === key ? { ...entry, ...patch } : entry)));
  }

  function addRow() {
    const id = nextCustomId(drafts);
    const key = `${id}-${Date.now()}`;
    setDrafts((list) => [
      ...list,
      {
        key,
        id,
        label: "Custom",
        vcpus: "4",
        memoryGb: "8",
        diskGb: String(DEFAULT_SANDBOX_DISK_GB),
      },
    ]);
  }

  function removeRow(key: string) {
    if (drafts.length <= 1) return;

    const remaining = drafts.filter((entry) => entry.key !== key);
    setDrafts(remaining);

    if (defaultKey === key && remaining[0]) {
      setDefaultKey(remaining[0].key);
    }
  }

  async function run(action: () => Promise<boolean>) {
    setBusy(true);
    try {
      await action();
    } finally {
      setBusy(false);
    }
  }

  return (
    <Form
      className="flex flex-col gap-4 py-4"
      onSubmit={(event) => {
        event.preventDefault();

        if (!validation.ok) return;

        void run(() => onSave(validation.catalog));
      }}
    >
      <div className="flex flex-col gap-3">
        {drafts.map((entry) => {
          const isDefault = entry.key === defaultKey;
          const name = entry.label.trim() || entry.id.trim() || "size";
          return (
            <div
              key={entry.key}
              className="grid grid-cols-1 gap-2 rounded-lg border border-border p-3 sm:grid-cols-[auto_1fr_1fr_5rem_5rem_5rem_auto] sm:items-end"
            >
              <div className="flex flex-col gap-1">
                <span className="text-xs font-medium text-muted-foreground">Default</span>
                <ActionTooltip
                  label={isDefault ? "Default machine size" : "Set as default machine size"}
                >
                  <Button
                    type="button"
                    variant={isDefault ? "default" : "outline"}
                    size="icon-sm"
                    disabled={busy}
                    aria-pressed={isDefault}
                    aria-label={isDefault ? `${name} is default` : `Set ${name} as default`}
                    onClick={() => setDefaultKey(entry.key)}
                  >
                    {isDefault ? (
                      <IconStarFilled className="size-3.5" />
                    ) : (
                      <IconStar className="size-3.5" />
                    )}
                  </Button>
                </ActionTooltip>
              </div>
              <div className="flex flex-col gap-1">
                <Label htmlFor={`size-id-${entry.key}`} className="text-xs text-muted-foreground">
                  ID
                </Label>
                <Input
                  id={`size-id-${entry.key}`}
                  maxLength={32}
                  disabled={busy}
                  value={entry.id}
                  placeholder="standard"
                  onChange={(event) => updateRow(entry.key, { id: event.target.value })}
                />
              </div>
              <div className="flex flex-col gap-1">
                <Label
                  htmlFor={`size-label-${entry.key}`}
                  className="text-xs text-muted-foreground"
                >
                  Label
                </Label>
                <Input
                  id={`size-label-${entry.key}`}
                  maxLength={60}
                  disabled={busy}
                  value={entry.label}
                  placeholder="Standard"
                  onChange={(event) => updateRow(entry.key, { label: event.target.value })}
                />
              </div>
              <div className="flex flex-col gap-1">
                <Label
                  htmlFor={`size-vcpus-${entry.key}`}
                  className="text-xs text-muted-foreground"
                >
                  vCPU
                </Label>
                <Input
                  id={`size-vcpus-${entry.key}`}
                  type="number"
                  min={1}
                  max={128}
                  disabled={busy}
                  value={entry.vcpus}
                  onChange={(event) => updateRow(entry.key, { vcpus: event.target.value })}
                />
              </div>
              <div className="flex flex-col gap-1">
                <Label htmlFor={`size-ram-${entry.key}`} className="text-xs text-muted-foreground">
                  RAM (GB)
                </Label>
                <Input
                  id={`size-ram-${entry.key}`}
                  type="number"
                  min={1}
                  max={512}
                  disabled={busy}
                  value={entry.memoryGb}
                  onChange={(event) => updateRow(entry.key, { memoryGb: event.target.value })}
                />
              </div>
              <div className="flex flex-col gap-1">
                <Label htmlFor={`size-disk-${entry.key}`} className="text-xs text-muted-foreground">
                  Disk (GB)
                </Label>
                <Input
                  id={`size-disk-${entry.key}`}
                  type="number"
                  min={1}
                  max={2048}
                  disabled={busy}
                  value={entry.diskGb}
                  onChange={(event) => updateRow(entry.key, { diskGb: event.target.value })}
                />
              </div>
              <ActionTooltip label="Remove size">
                <span className="inline-flex">
                  <Button
                    type="button"
                    variant="ghost"
                    size="icon-sm"
                    disabled={busy || drafts.length <= 1}
                    aria-label={`Remove ${name}`}
                    onClick={() => removeRow(entry.key)}
                  >
                    <IconTrash className="size-3.5" />
                  </Button>
                </span>
              </ActionTooltip>
            </div>
          );
        })}
      </div>

      {!validation.ok && <p className="text-xs text-destructive">{validation.message}</p>}

      <div className="flex flex-wrap gap-2">
        <Button
          type="button"
          variant="outline"
          size="sm"
          disabled={busy || drafts.length >= 20}
          onClick={addRow}
        >
          <IconPlus className="size-3.5" />
          Add size
        </Button>
        <Button type="submit" size="sm" disabled={busy || !validation.ok}>
          Save sizes
        </Button>
        <Button
          type="button"
          variant="outline"
          size="sm"
          disabled={busy}
          onClick={() => void run(onReset)}
        >
          Reset to defaults
        </Button>
      </div>
    </Form>
  );
}

export function CloudSizesSection() {
  const { catalog, revision, failed, save, reset } = useCloudSizes();

  if (failed) return <p className="py-6 text-sm text-muted-foreground">{failed}</p>;

  if (!catalog) return null;

  return (
    <SettingsSection
      title="Machine sizes"
      description="Available Aven Cloud machine sizes and the default for new projects."
    >
      <SizesForm
        key={`${revision}:${JSON.stringify(catalog)}`}
        current={catalog}
        onSave={save}
        onReset={reset}
      />
    </SettingsSection>
  );
}
