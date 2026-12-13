import { IconChevronRight } from "@tabler/icons-react";
import { Link } from "@tanstack/react-router";
import { useRef, useState } from "react";

import { Button } from "@aven/ui/button";
import { Popover, PopoverContent, PopoverTrigger } from "@aven/ui/popover";
import { SettingsRow, SettingsSection } from "@aven/ui/settings-section";
import { ModelChoiceList } from "@/modules/providers/components/model-choice-list";
import { ProviderLogo } from "@/modules/providers/components/provider-logo";
import { useModelChoices } from "@/modules/providers/hooks/use-model-choices";
import { useProviders } from "@/modules/providers/hooks/use-providers";
import { EffortSlider } from "@/modules/threads/components/effort-slider";

export function DefaultModelSection() {
  const [open, setOpen] = useState(false);
  const [pickedEffort, setPickedEffort] = useState<string | null>(null);
  const effortSeq = useRef(0);
  const { setDefaultModel, setDefaultEffort } = useProviders();
  const { providers: every, byProvider, choices: all, loading, labelOf } = useModelChoices();
  const providers = every.filter((item) => !item.managed);
  const choices = all.filter((choice) => !choice.provider.managed);
  const provider = providers.find((item) => item.isDefault) ?? providers[0];
  const modelId = provider?.modelId ?? null;
  const managed = providers.length === 0 ? every[0] : undefined;

  const control = provider && modelId ? byProvider[provider.id]?.efforts[modelId] : undefined;
  const levels = control?.options ?? [];
  const fallbackEffort =
    control?.defaultValue ?? (levels.includes("medium") ? "medium" : levels[0]);
  const savedEffort =
    provider?.reasoningEffort && levels.includes(provider.reasoningEffort)
      ? provider.reasoningEffort
      : fallbackEffort;
  const effort = pickedEffort && levels.includes(pickedEffort) ? pickedEffort : savedEffort;

  function modelLabel() {
    if (provider && modelId) return labelOf(provider.id, modelId);

    return "Choose a model";
  }

  return (
    <SettingsSection title="Default model">
      <SettingsRow title="Model" description="Used for new threads and bots.">
        {providers.length === 0 && !managed && (
          <Link to="/settings/providers" className="text-sm text-muted-foreground underline">
            Add a provider first
          </Link>
        )}
        {providers.length === 0 && managed && (
          <span className="text-sm text-muted-foreground">
            {managed.modelId ? labelOf(managed.id, managed.modelId) : managed.name}
          </span>
        )}
        {providers.length > 0 && (
          <Popover open={open} onOpenChange={setOpen}>
            <PopoverTrigger
              render={
                <Button
                  variant="outline"
                  size="sm"
                  aria-label="Default model"
                  className="max-w-64"
                />
              }
            >
              {provider && modelId && (
                <ProviderLogo kind={provider.kind} baseUrl={provider.baseUrl} />
              )}
              <span className="truncate">{modelLabel()}</span>
              <IconChevronRight />
            </PopoverTrigger>
            <PopoverContent align="end" className="w-80 max-w-[calc(100vw-2rem)] p-3">
              <ModelChoiceList
                providers={providers}
                choices={choices}
                loading={loading}
                selected={provider ? { providerId: provider.id, modelId } : undefined}
                onSelect={(choice) => {
                  setOpen(false);

                  if (choice.provider.id === provider?.id && choice.modelId === modelId) return;

                  effortSeq.current += 1;
                  setPickedEffort(null);
                  void setDefaultModel(choice.provider, choice.modelId, choice.label);
                }}
              />
            </PopoverContent>
          </Popover>
        )}
      </SettingsRow>
      {provider && levels.length >= 2 && effort && (
        <SettingsRow
          title="Reasoning effort"
          description="Higher effort thinks longer and costs more."
        >
          <div className="min-w-64">
            <EffortSlider
              levels={levels}
              value={effort}
              onChange={(level) => {
                const seq = ++effortSeq.current;
                setPickedEffort(level);
                void setDefaultEffort(provider, level).finally(() => {
                  if (seq === effortSeq.current) setPickedEffort(null);
                });
              }}
            />
          </div>
        </SettingsRow>
      )}
    </SettingsSection>
  );
}
