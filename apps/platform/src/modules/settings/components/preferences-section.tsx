import { useState } from "react";

import { COMPACT_TOKENS } from "@aven/protocol/compaction";
import type { CompactionMode } from "@aven/protocol/types";
import { Input } from "@aven/ui/input";
import { SettingsRow, SettingsSection } from "@aven/ui/settings-section";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@aven/ui/select";
import { Switch } from "@aven/ui/switch";
import { useMediaQuery } from "@aven/ui/use-media-query";

import { finishedSoundOn, playChime, setFinishedSound } from "@/lib/chime";
import { FontPicker } from "@/modules/theme/components/font-picker";
import { ModePicker } from "@/modules/theme/components/mode-picker";
import { PalettePicker } from "@/modules/theme/components/palette-picker";
import { TextSizePicker } from "@/modules/theme/components/text-size-picker";

import { useThreadCompaction } from "../hooks/use-thread-compaction";
import { useTimezone } from "../hooks/use-timezone";

const zones = (current: string) => {
  const all = Intl.supportedValuesOf("timeZone");
  return all.includes(current) ? all : [current, ...all];
};

const COMPACTION_OPTIONS: readonly { value: CompactionMode; label: string }[] = [
  { value: "auto", label: "Automatic (70% of context)" },
  { value: "custom", label: "After token limit" },
  { value: "disabled", label: "Disabled" },
];

export function PreferencesSection() {
  const { timezone, save } = useTimezone();
  const compaction = useThreadCompaction();
  const [sound, setSound] = useState(finishedSoundOn);
  const wide = useMediaQuery("(min-width: 48rem)");

  return (
    <>
      <SettingsSection title="Appearance" description="Only affects this device.">
        <SettingsRow title="Mode" description="Light, dark, or System to follow this device.">
          <ModePicker />
        </SettingsRow>
        <PalettePicker />
        <SettingsRow
          title="Interface font"
          description="The font for the app's text. Code keeps its monospace font."
        >
          <FontPicker />
        </SettingsRow>
        {wide && (
          <>
            <SettingsRow
              title="Interface text size"
              description="The size of the app's text, everywhere."
            >
              <TextSizePicker scope="interface" label="Interface text size" />
            </SettingsRow>
            <SettingsRow
              title="Thread text size"
              description="The size of an agent's conversation in a thread, on top of the interface size."
            >
              <TextSizePicker scope="thread" label="Thread text size" />
            </SettingsRow>
            <SettingsRow
              title="Bot chat text size"
              description="The size of the conversation with a bot, on top of the interface size."
            >
              <TextSizePicker scope="bot" label="Bot chat text size" />
            </SettingsRow>
          </>
        )}
      </SettingsSection>
      <SettingsSection title="Sound" description="Only affects this device.">
        <SettingsRow
          title="Sounds"
          description="A soft chime when an agent finishes while you are in another tab or window, and a quieter note when someone mentions you."
        >
          <Switch
            aria-label="Sounds"
            checked={sound}
            onCheckedChange={(checked) => {
              setSound(checked);
              setFinishedSound(checked);

              if (checked) playChime();
            }}
          />
        </SettingsRow>
      </SettingsSection>
      <SettingsSection title="Time" description="Follows you to every device.">
        <SettingsRow
          title="Timezone"
          description="The clock your bots use when you ask for something at a time, such as every morning."
        >
          <Select value={timezone} onValueChange={(value) => value && void save(String(value))}>
            <SelectTrigger aria-label="Timezone">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              {zones(timezone).map((zone) => (
                <SelectItem key={zone} value={zone}>
                  {zone}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
        </SettingsRow>
      </SettingsSection>
      <SettingsSection title="Threads" description="Follows you to every device.">
        <SettingsRow
          title="Auto-compaction"
          description="Fold earlier turns into a summary when a thread's context grows long. Projects can override this, and Claude and Codex threads keep their own compaction."
        >
          <div className="flex flex-wrap items-center gap-2">
            <Select
              items={[...COMPACTION_OPTIONS]}
              value={compaction.mode}
              onValueChange={(value) => {
                if (value) void compaction.chooseMode(value as CompactionMode);
              }}
            >
              <SelectTrigger aria-label="Auto-compaction">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {COMPACTION_OPTIONS.map((option) => (
                  <SelectItem key={option.value} value={option.value}>
                    {option.label}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
            {compaction.mode === "custom" && (
              <Input
                type="number"
                inputMode="numeric"
                aria-label="Compact threads after this many tokens"
                className="w-36"
                min={COMPACT_TOKENS.min}
                max={COMPACT_TOKENS.max}
                step={1000}
                value={compaction.text}
                onChange={(event) => compaction.setText(event.target.value)}
                onBlur={() => void compaction.commitTokens()}
                onKeyDown={(event) => {
                  if (event.key === "Enter") event.currentTarget.blur();
                }}
              />
            )}
          </div>
        </SettingsRow>
      </SettingsSection>
    </>
  );
}
