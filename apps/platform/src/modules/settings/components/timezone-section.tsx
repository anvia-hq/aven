import { SettingsRow, SettingsSection } from "@aven/ui/settings-section";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@aven/ui/select";

import { useTimezone } from "../hooks/use-timezone";

const ALL_TIMEZONES = Intl.supportedValuesOf("timeZone");

const zones = (current: string) =>
  ALL_TIMEZONES.includes(current) ? ALL_TIMEZONES : [current, ...ALL_TIMEZONES];

export function TimezoneSection() {
  const { timezone, save } = useTimezone();

  return (
    <SettingsSection title="Time">
      <SettingsRow title="Timezone" description="Used for scheduled bot tasks across devices.">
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
  );
}
