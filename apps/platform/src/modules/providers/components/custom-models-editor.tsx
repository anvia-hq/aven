import type { CustomModelSpec, CustomWireProtocol } from "@aven/protocol/types";
import { IconChevronDown, IconPlus, IconTrash } from "@tabler/icons-react";
import { useState } from "react";

import { Button } from "@aven/ui/button";
import { Collapsible, CollapsibleContent, CollapsibleTrigger } from "@aven/ui/collapsible";
import { Input } from "@aven/ui/input";
import { Label } from "@aven/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@aven/ui/select";

const PROTOCOL_OPTIONS: { value: CustomWireProtocol; label: string }[] = [
  { value: "openai-chat", label: "OpenAI Chat Completions" },
  { value: "openai-responses", label: "OpenAI Responses" },
  { value: "anthropic", label: "Anthropic Messages" },
];

const MODEL_PROTOCOL_OPTIONS: { value: string; label: string }[] = [
  { value: "inherit", label: "Inherit provider" },
  ...PROTOCOL_OPTIONS,
];

const IMAGES_OPTIONS = [
  { value: "auto", label: "Auto" },
  { value: "yes", label: "Yes" },
  { value: "no", label: "No" },
];

type Props = {
  isPreset: boolean;
  selectedModelId: string;
  detectedContextWindow?: number;
  wireProtocol: CustomWireProtocol;
  catalogVendor: string;
  customModels: CustomModelSpec[];
  onWireProtocolChange: (next: CustomWireProtocol) => void;
  onCatalogVendorChange: (next: string) => void;
  onCustomModelsChange: (next: CustomModelSpec[]) => void;
  className?: string;
};

export function CustomModelsEditor({
  isPreset,
  selectedModelId,
  detectedContextWindow,
  wireProtocol,
  catalogVendor,
  customModels,
  onWireProtocolChange,
  onCatalogVendorChange,
  onCustomModelsChange,
  className,
}: Props) {
  const [open, setOpen] = useState(
    customModels.length > 0 || wireProtocol !== "openai-chat" || catalogVendor !== "",
  );

  function updateAt(index: number, patch: Partial<CustomModelSpec>) {
    onCustomModelsChange(
      customModels.map((item, i) => (i === index ? { ...item, ...patch } : item)),
    );
  }

  function removeAt(index: number) {
    onCustomModelsChange(customModels.filter((_, i) => i !== index));
  }

  function addModel(initialId = "") {
    const id = initialId && !customModels.some((item) => item.id === initialId) ? initialId : "";
    onCustomModelsChange([...customModels, { id }]);
    setOpen(true);
  }

  const canQuickOverride =
    selectedModelId !== "" && !customModels.some((item) => item.id === selectedModelId);

  return (
    <Collapsible open={open} onOpenChange={setOpen} className={className}>
      <CollapsibleTrigger
        render={
          <Button
            type="button"
            variant="ghost"
            size="xs"
            className="h-auto px-0 py-1 text-xs font-medium text-muted-foreground hover:bg-transparent hover:text-foreground"
          />
        }
      >
        <span>Advanced &amp; custom models</span>
        <IconChevronDown
          aria-hidden
          className={`size-3.5 transition-transform duration-150 ease-out motion-reduce:transition-none ${open ? "rotate-180" : ""}`}
        />
      </CollapsibleTrigger>
      <CollapsibleContent className="flex flex-col gap-3 pt-2">
        {!isPreset && (
          <div className="grid gap-3 sm:grid-cols-2">
            <div className="flex min-w-0 flex-col gap-1.5">
              <Label className="text-xs font-medium text-muted-foreground">Wire protocol</Label>
              <Select
                items={PROTOCOL_OPTIONS}
                value={wireProtocol}
                onValueChange={(next) => {
                  if (next) onWireProtocolChange(next as CustomWireProtocol);
                }}
              >
                <SelectTrigger className="h-8 w-full rounded-lg border-input px-2.5 text-sm font-normal">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  {PROTOCOL_OPTIONS.map((option) => (
                    <SelectItem key={option.value} value={option.value}>
                      {option.label}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
            <div className="flex min-w-0 flex-col gap-1.5">
              <Label className="text-xs font-medium text-muted-foreground">
                Catalog vendor (optional)
              </Label>
              <Input
                value={catalogVendor}
                onChange={(event) => onCatalogVendorChange(event.target.value)}
                placeholder="Auto-detect (e.g. openrouter, deepseek)"
              />
            </div>
          </div>
        )}
        <div className="flex flex-col gap-2">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <span className="text-xs font-medium text-muted-foreground">
              Custom models &amp; overrides
            </span>
            <div className="flex items-center gap-1.5">
              {canQuickOverride && (
                <Button
                  type="button"
                  variant="outline"
                  size="xs"
                  onClick={() => addModel(selectedModelId)}
                >
                  <IconPlus className="size-3" />
                  Override {selectedModelId}
                </Button>
              )}
              <Button type="button" variant="outline" size="xs" onClick={() => addModel()}>
                <IconPlus className="size-3" />
                Add model
              </Button>
            </div>
          </div>
          {customModels.map((spec, index) => {
            let imagesValue = "auto";

            if (spec.supportsImages === true) imagesValue = "yes";
            else if (spec.supportsImages === false) imagesValue = "no";

            const effortText = spec.effortLevels ? spec.effortLevels.join(", ") : "";

            return (
              <div
                key={index}
                className="flex flex-col gap-2 rounded-lg border border-border bg-muted/20 p-2.5"
              >
                <div className="flex items-center gap-2">
                  <Input
                    value={spec.id}
                    onChange={(event) => updateAt(index, { id: event.target.value })}
                    placeholder="Model ID (e.g. my-org/custom-70b)"
                    className="h-8 flex-1"
                  />
                  <Input
                    value={spec.label ?? ""}
                    onChange={(event) =>
                      updateAt(index, { label: event.target.value || undefined })
                    }
                    placeholder="Display name (optional)"
                    className="h-8 flex-1"
                  />
                  <Button
                    type="button"
                    variant="ghost"
                    size="icon-xs"
                    aria-label="Remove custom model"
                    onClick={() => removeAt(index)}
                    className="text-muted-foreground hover:text-destructive"
                  >
                    <IconTrash className="size-3.5" />
                  </Button>
                </div>
                <div className="grid gap-2 sm:grid-cols-4">
                  <div className="flex min-w-0 flex-col gap-1">
                    <Label className="text-[11px] text-muted-foreground">Context tokens</Label>
                    <Input
                      type="number"
                      min={1024}
                      max={10_000_000}
                      value={spec.contextWindow ?? ""}
                      onChange={(event) => {
                        const raw = event.target.value.trim();
                        const parsed = raw ? Number.parseInt(raw, 10) : undefined;
                        updateAt(index, {
                          contextWindow:
                            parsed && Number.isFinite(parsed) && parsed > 0 ? parsed : undefined,
                        });
                      }}
                      placeholder={detectedContextWindow ? String(detectedContextWindow) : "128000"}
                      className="h-8"
                    />
                  </div>
                  <div className="flex min-w-0 flex-col gap-1">
                    <Label className="text-[11px] text-muted-foreground">Effort levels</Label>
                    <Input
                      value={effortText}
                      onChange={(event) => {
                        const raw = event.target.value;
                        const levels = raw.split(",").flatMap((part) => {
                          const trimmed = part.trim();
                          return trimmed ? [trimmed] : [];
                        });
                        updateAt(index, { effortLevels: levels.length > 0 ? levels : undefined });
                      }}
                      placeholder="low, medium, high"
                      className="h-8"
                    />
                  </div>
                  <div className="flex min-w-0 flex-col gap-1">
                    <Label className="text-[11px] text-muted-foreground">Images</Label>
                    <Select
                      items={IMAGES_OPTIONS}
                      value={imagesValue}
                      onValueChange={(next) => {
                        if (next === "yes") updateAt(index, { supportsImages: true });
                        else if (next === "no") updateAt(index, { supportsImages: false });
                        else updateAt(index, { supportsImages: undefined });
                      }}
                    >
                      <SelectTrigger className="h-8 w-full rounded-lg border-input px-2 text-xs font-normal">
                        <SelectValue />
                      </SelectTrigger>
                      <SelectContent>
                        {IMAGES_OPTIONS.map((option) => (
                          <SelectItem key={option.value} value={option.value}>
                            {option.label}
                          </SelectItem>
                        ))}
                      </SelectContent>
                    </Select>
                  </div>
                  {!isPreset && (
                    <div className="flex min-w-0 flex-col gap-1">
                      <Label className="text-[11px] text-muted-foreground">Protocol</Label>
                      <Select
                        items={MODEL_PROTOCOL_OPTIONS}
                        value={spec.wireProtocol ?? "inherit"}
                        onValueChange={(next) =>
                          updateAt(index, {
                            wireProtocol:
                              next && next !== "inherit" ? (next as CustomWireProtocol) : undefined,
                          })
                        }
                      >
                        <SelectTrigger className="h-8 w-full rounded-lg border-input px-2 text-xs font-normal">
                          <SelectValue />
                        </SelectTrigger>
                        <SelectContent>
                          {MODEL_PROTOCOL_OPTIONS.map((option) => (
                            <SelectItem key={option.value} value={option.value}>
                              {option.label}
                            </SelectItem>
                          ))}
                        </SelectContent>
                      </Select>
                    </div>
                  )}
                </div>
              </div>
            );
          })}
        </div>
      </CollapsibleContent>
    </Collapsible>
  );
}
