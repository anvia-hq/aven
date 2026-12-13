import { useState } from "react";

import { SettingsRow, SettingsSection } from "@aven/ui/settings-section";
import { Switch } from "@aven/ui/switch";
import { useMediaQuery } from "@aven/ui/use-media-query";

import { finishedSoundOn, playChime, setFinishedSound } from "@/lib/chime";
import { FontPicker } from "@/modules/theme/components/font-picker";
import { ModePicker } from "@/modules/theme/components/mode-picker";
import { PalettePicker } from "@/modules/theme/components/palette-picker";
import { TextSizePicker } from "@/modules/theme/components/text-size-picker";

export function AppearanceSection() {
  const [sound, setSound] = useState(finishedSoundOn);
  const wide = useMediaQuery("(min-width: 48rem)");

  return (
    <>
      <SettingsSection title="Theme" description="Only affects this device.">
        <SettingsRow title="Mode" description="Light, dark, or match this device.">
          <ModePicker />
        </SettingsRow>
        <PalettePicker />
        <SettingsRow title="Interface font" description="Code keeps its monospace font.">
          <FontPicker />
        </SettingsRow>
        {wide && (
          <>
            <SettingsRow title="Interface text size">
              <TextSizePicker scope="interface" label="Interface text size" />
            </SettingsRow>
            <SettingsRow title="Thread text size" description="Scales on top of interface size.">
              <TextSizePicker scope="thread" label="Thread text size" />
            </SettingsRow>
            <SettingsRow title="Bot chat text size" description="Scales on top of interface size.">
              <TextSizePicker scope="bot" label="Bot chat text size" />
            </SettingsRow>
          </>
        )}
      </SettingsSection>
      <SettingsSection title="Sound" description="Only affects this device.">
        <SettingsRow
          title="Sounds"
          description="Chime when an agent finishes in the background or you're mentioned."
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
    </>
  );
}
