import { IconChevronDown, IconPlus, IconTrash } from "@tabler/icons-react";
import { useState } from "react";

import { CLOUD_MACHINE_SIZE_ID, DEFAULT_SANDBOX_DISK_GB } from "@aven/protocol/runtimes";
import { Badge } from "@aven/ui/badge";
import { Button } from "@aven/ui/button";
import { Collapsible, CollapsibleContent, CollapsibleTrigger } from "@aven/ui/collapsible";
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
  | { ok: false; message: string; key?: string };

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
        key: draft.key,
        message: "Each size ID must use lowercase letters, numbers, or hyphens (1–32 chars).",
      };
    }

    if (seen.has(id)) {
      return { ok: false, key: draft.key, message: `Duplicate size ID "${id}".` };
    }

    if (!label || label.length > 60) {
      return {
        ok: false,
        key: draft.key,
        message: `Label for "${id}" must be 1–60 characters.`,
      };
    }

    if (vcpus === null) {
      return {
        ok: false,
        key: draft.key,
        message: `vCPU for "${label}" must be a whole number (1–128).`,
      };
    }

    if (memoryGb === null) {
      return {
        ok: false,
        key: draft.key,
        message: `RAM for "${label}" must be a whole number in GB (1–512).`,
      };
    }

    if (diskGb === null) {
      return {
        ok: false,
        key: draft.key,
        message: `Disk for "${label}" must be a whole number in GB (1–2048).`,
      };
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

function sameCatalog(a: CloudMachineSizeCatalog, b: CloudMachineSizeCatalog) {
  if (a.defaultSizeId !== b.defaultSizeId || a.sizes.length !== b.sizes.length) return false;

  return a.sizes.every((left, index) => {
    const right = b.sizes[index];
    return (
      right !== undefined &&
      left.id === right.id &&
      left.label === right.label &&
      left.vcpus === right.vcpus &&
      left.memoryGb === right.memoryGb &&
      left.diskGb === right.diskGb
    );
  });
}

function SpecMetric({ value, unit }: { value: string; unit: string }) {
  return (
    <span className="inline-flex items-baseline gap-1 text-xs tabular-nums">
      <span className="font-medium text-foreground">{value.trim() || "—"}</span>
      <span className="text-muted-foreground">{unit}</span>
    </span>
  );
}

function SizeRow({
  entry,
  isDefault,
  open,
  busy,
  canRemove,
  hasError,
  onOpenChange,
  onSetDefault,
  onUpdate,
  onRemove,
}: {
  entry: SizeDraft;
  isDefault: boolean;
  open: boolean;
  busy: boolean;
  canRemove: boolean;
  hasError: boolean;
  onOpenChange: (open: boolean) => void;
  onSetDefault: () => void;
  onUpdate: (patch: Partial<Omit<SizeDraft, "key">>) => void;
  onRemove: () => void;
}) {
  const name = entry.label.trim() || entry.id.trim() || "Untitled size";

  return (
    <li aria-label={name} className="min-w-0">
      <Collapsible open={open} onOpenChange={onOpenChange}>
        <div
          className={`group/row relative flex items-center gap-3 px-4 py-3 transition-colors duration-150 ${open ? "bg-muted/35" : "hover:bg-muted/25"}`}
        >
          <div className="flex min-w-0 flex-1 flex-col gap-1 sm:flex-row sm:items-center sm:gap-4">
            <div className="flex min-w-0 flex-1 flex-col gap-0.5">
              <div className="flex flex-wrap items-center gap-2">
                <span className="truncate text-sm font-medium text-foreground">{name}</span>
                {isDefault && <Badge variant="secondary">Default</Badge>}
                {hasError && (
                  <span className="text-xs font-medium text-destructive">Needs attention</span>
                )}
              </div>
              <span className="truncate font-mono text-xs text-muted-foreground">
                {entry.id.trim() || "no-id"}
              </span>
            </div>
            <div className="flex shrink-0 items-center gap-4 sm:grid sm:grid-cols-[4.5rem_5.25rem_5rem] sm:gap-3">
              <SpecMetric value={entry.vcpus} unit="vCPU" />
              <SpecMetric value={entry.memoryGb} unit="GB RAM" />
              <SpecMetric value={entry.diskGb} unit="GB disk" />
            </div>
          </div>
          <div className="flex shrink-0 items-center gap-1">
            {!isDefault && (
              <Button
                type="button"
                variant="ghost"
                size="xs"
                disabled={busy}
                aria-label={`Set ${name} as default`}
                className="relative z-10 text-muted-foreground hover:text-foreground"
                onClick={onSetDefault}
              >
                Set default
              </Button>
            )}
            <CollapsibleTrigger
              render={
                <Button
                  type="button"
                  variant="ghost"
                  size="xs"
                  className="text-muted-foreground hover:bg-transparent hover:text-foreground group-hover/row:text-foreground after:absolute after:inset-0"
                />
              }
            >
              <span>Edit</span>
              <IconChevronDown
                aria-hidden
                className={`size-3.5 transition-transform duration-150 ease-out motion-reduce:transition-none ${open ? "rotate-180" : ""}`}
              />
            </CollapsibleTrigger>
          </div>
        </div>
        <CollapsibleContent className="h-(--collapsible-panel-height) overflow-hidden transition-[height,opacity] duration-200 ease-out data-ending-style:h-0 data-ending-style:opacity-0 data-starting-style:h-0 data-starting-style:opacity-0 motion-reduce:transition-none">
          <div className="flex flex-col gap-4 border-t border-border/60 bg-background/50 p-4">
            <div className="grid gap-x-4 gap-y-3.5 sm:grid-cols-2">
              <div className="flex min-w-0 flex-col gap-1.5">
                <Label
                  htmlFor={`size-label-${entry.key}`}
                  className="text-xs font-medium text-muted-foreground"
                >
                  Label
                </Label>
                <Input
                  id={`size-label-${entry.key}`}
                  maxLength={60}
                  disabled={busy}
                  value={entry.label}
                  placeholder="Standard"
                  onChange={(event) => onUpdate({ label: event.target.value })}
                />
              </div>
              <div className="flex min-w-0 flex-col gap-1.5">
                <Label
                  htmlFor={`size-id-${entry.key}`}
                  className="text-xs font-medium text-muted-foreground"
                >
                  ID
                </Label>
                <Input
                  id={`size-id-${entry.key}`}
                  maxLength={32}
                  disabled={busy}
                  value={entry.id}
                  placeholder="standard"
                  className="font-mono"
                  onChange={(event) => onUpdate({ id: event.target.value })}
                />
              </div>
            </div>
            <div className="grid grid-cols-3 gap-x-4 gap-y-3.5">
              <div className="flex min-w-0 flex-col gap-1.5">
                <Label
                  htmlFor={`size-vcpus-${entry.key}`}
                  className="text-xs font-medium text-muted-foreground"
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
                  className="tabular-nums"
                  onChange={(event) => onUpdate({ vcpus: event.target.value })}
                />
              </div>
              <div className="flex min-w-0 flex-col gap-1.5">
                <Label
                  htmlFor={`size-ram-${entry.key}`}
                  className="text-xs font-medium text-muted-foreground"
                >
                  RAM (GB)
                </Label>
                <Input
                  id={`size-ram-${entry.key}`}
                  type="number"
                  min={1}
                  max={512}
                  disabled={busy}
                  value={entry.memoryGb}
                  className="tabular-nums"
                  onChange={(event) => onUpdate({ memoryGb: event.target.value })}
                />
              </div>
              <div className="flex min-w-0 flex-col gap-1.5">
                <Label
                  htmlFor={`size-disk-${entry.key}`}
                  className="text-xs font-medium text-muted-foreground"
                >
                  Disk (GB)
                </Label>
                <Input
                  id={`size-disk-${entry.key}`}
                  type="number"
                  min={1}
                  max={2048}
                  disabled={busy}
                  value={entry.diskGb}
                  className="tabular-nums"
                  onChange={(event) => onUpdate({ diskGb: event.target.value })}
                />
              </div>
            </div>
            <div className="flex items-center justify-between gap-2">
              <Button
                type="button"
                variant="ghost"
                size="sm"
                disabled={busy || !canRemove}
                aria-label={`Remove ${name}`}
                className="text-destructive hover:bg-destructive/10 hover:text-destructive"
                onClick={onRemove}
              >
                <IconTrash className="size-3.5" />
                Remove
              </Button>
              <Button type="button" variant="ghost" size="sm" onClick={() => onOpenChange(false)}>
                Done
              </Button>
            </div>
          </div>
        </CollapsibleContent>
      </Collapsible>
    </li>
  );
}

function SizesForm({ current, onSave, onReset }: FormProps) {
  const initialDrafts = toDrafts(current.sizes);
  const initialDefault =
    initialDrafts.find((entry) => entry.id === current.defaultSizeId)?.key ??
    initialDrafts[0]?.key ??
    "";
  const [drafts, setDrafts] = useState<SizeDraft[]>(initialDrafts);
  const [defaultKey, setDefaultKey] = useState<string>(initialDefault);
  const [openKey, setOpenKey] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const validation = validateCatalog(drafts, defaultKey);
  const dirty = !validation.ok || !sameCatalog(validation.catalog, current);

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
    setOpenKey(key);
  }

  function removeRow(key: string) {
    if (drafts.length <= 1) return;

    const remaining = drafts.filter((entry) => entry.key !== key);
    setDrafts(remaining);

    if (openKey === key) setOpenKey(null);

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
      className="flex flex-col gap-3"
      onSubmit={(event) => {
        event.preventDefault();

        if (busy || !dirty || !validation.ok) return;

        void run(() => onSave(validation.catalog));
      }}
    >
      <ul
        aria-label="Machine sizes"
        className="flex flex-col divide-y divide-border overflow-hidden rounded-xl border border-border bg-card/50"
      >
        {drafts.map((entry) => (
          <SizeRow
            key={entry.key}
            entry={entry}
            isDefault={entry.key === defaultKey}
            open={openKey === entry.key}
            busy={busy}
            canRemove={drafts.length > 1}
            hasError={!validation.ok && validation.key === entry.key}
            onOpenChange={(next) => setOpenKey(next ? entry.key : null)}
            onSetDefault={() => setDefaultKey(entry.key)}
            onUpdate={(patch) => updateRow(entry.key, patch)}
            onRemove={() => removeRow(entry.key)}
          />
        ))}
      </ul>

      {!validation.ok && (
        <p role="alert" className="text-xs text-destructive">
          {validation.message}
        </p>
      )}

      <div className="flex flex-wrap items-center justify-between gap-2 pt-1">
        <div className="flex flex-wrap items-center gap-2">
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
          <Button
            type="button"
            variant="ghost"
            size="sm"
            disabled={busy}
            className="text-muted-foreground hover:text-foreground"
            onClick={() => void run(onReset)}
          >
            Reset to defaults
          </Button>
        </div>
        <div className="flex items-center gap-3">
          {dirty && <span className="text-xs text-muted-foreground">Unsaved changes</span>}
          <Button type="submit" size="sm" disabled={busy || !dirty || !validation.ok}>
            Save sizes
          </Button>
        </div>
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
