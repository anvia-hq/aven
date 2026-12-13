import { IconChevronRight } from "@tabler/icons-react";
import { Link } from "@tanstack/react-router";
import { useState } from "react";

import { Button } from "@aven/ui/button";
import { Popover, PopoverContent, PopoverTrigger } from "@aven/ui/popover";
import { SettingsRow, SettingsSection } from "@aven/ui/settings-section";
import { Switch } from "@aven/ui/switch";
import { ModelChoiceList } from "@/modules/providers/components/model-choice-list";
import { ProviderLogo } from "@/modules/providers/components/provider-logo";
import { useModelChoices } from "@/modules/providers/hooks/use-model-choices";

import { useFollowUpSettings } from "../hooks/use-follow-up-settings";

export function SmallModelsSection() {
  const [open, setOpen] = useState(false);
  const { settings, save } = useFollowUpSettings();
  const { providers: every, choices: all, loading, labelOf } = useModelChoices();
  const providers = every.filter((item) => item.backend === "native");
  const choices = all.filter((choice) => choice.provider.backend === "native");
  const provider = providers.find((item) => item.id === settings?.providerId);
  const modelId = settings?.modelId ?? provider?.modelId ?? null;
  const serverModel = settings?.serverModel ?? null;
  const usesServerModel = serverModel !== null && !provider;

  function modelLabel() {
    if (provider && modelId) return labelOf(provider.id, modelId);

    return usesServerModel ? "Provided by this server" : "Choose a model";
  }

  return (
    <SettingsSection
      title="Small models"
      description="Fast model for lightweight tasks like titles and reply suggestions."
    >
      <SettingsRow
        title="Follow-up suggestions"
        description="Suggest quick reply buttons after an agent finishes."
      >
        <Switch
          aria-label="Follow-up suggestions"
          checked={settings?.enabled ?? false}
          disabled={settings === null || (providers.length === 0 && serverModel === null)}
          onCheckedChange={(enabled) => {
            if (!settings) return;

            const fallback = serverModel
              ? undefined
              : (providers.find((item) => item.isDefault) ?? providers[0]);
            void save({
              enabled,
              providerId: settings.providerId ?? fallback?.id ?? null,
              modelId: settings.modelId,
            });
          }}
        />
      </SettingsRow>
      <SettingsRow title="Model" description="A Haiku-class or mini model is enough.">
        {providers.length === 0 && serverModel === null && (
          <Link to="/settings/providers" className="text-sm text-muted-foreground underline">
            Add a provider first
          </Link>
        )}
        {providers.length === 0 && serverModel !== null && (
          <span className="text-sm text-muted-foreground">Provided by this server</span>
        )}
        {providers.length > 0 && (
          <Popover open={open} onOpenChange={setOpen}>
            <PopoverTrigger render={<Button variant="outline" size="sm" className="max-w-64" />}>
              {provider && <ProviderLogo kind={provider.kind} baseUrl={provider.baseUrl} />}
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
                  void save({
                    enabled: settings?.enabled ?? false,
                    providerId: choice.provider.id,
                    modelId: choice.modelId,
                  });
                }}
              />
            </PopoverContent>
          </Popover>
        )}
      </SettingsRow>
    </SettingsSection>
  );
}
