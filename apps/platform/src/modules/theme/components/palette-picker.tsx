import { IconChevronLeft, IconChevronRight } from "@tabler/icons-react";
import { cn } from "cn";
import { useEffect, useRef } from "react";

import { ActionTooltip } from "@/components/action-tooltip";
import { Button } from "@aven/ui/button";
import { ToggleGroup } from "@aven/ui/toggle-group";

import { PALETTES } from "../catalog";
import { useRailScroll } from "../hooks/use-rail-scroll";
import { useTheme } from "../hooks/use-theme";
import type { Palette } from "../types";
import { PaletteCard } from "./palette-card";

function revealCard(rail: HTMLElement, palette: Palette, behavior: ScrollBehavior) {
  const card = rail.querySelector<HTMLElement>(`[data-palette="${palette}"]`);

  if (!card) return;

  const railRect = rail.getBoundingClientRect();
  const cardRect = card.getBoundingClientRect();

  if (cardRect.left >= railRect.left && cardRect.right <= railRect.right) return;

  card.scrollIntoView({ block: "nearest", inline: "nearest", behavior });
}

export function PalettePicker() {
  const { palette, resolvedTheme, setPalette } = useTheme();
  const rail = useRef<HTMLDivElement>(null);
  const mounted = useRef(false);
  const { atStart, atEnd, onScroll, page } = useRailScroll(rail);

  useEffect(() => {
    const behavior: ScrollBehavior = mounted.current ? "smooth" : "instant";
    mounted.current = true;

    if (rail.current) revealCard(rail.current, palette, behavior);
  }, [palette]);

  return (
    <div className="flex flex-col gap-3 border-b py-4">
      <div className="flex items-start gap-3">
        <div className="flex min-w-0 flex-1 flex-col gap-0.5">
          <h3 id="theme-palette-title" className="text-sm font-medium">
            Theme
          </h3>
          <p className="text-xs text-pretty text-muted-foreground">Color palette for the app.</p>
        </div>
        <div className="flex shrink-0 items-center gap-1">
          <ActionTooltip label="Previous themes">
            <span className="inline-flex">
              <Button
                variant="outline"
                size="icon-sm"
                aria-label="Previous themes"
                disabled={atStart}
                onClick={() => page(-1)}
              >
                <IconChevronLeft />
              </Button>
            </span>
          </ActionTooltip>
          <ActionTooltip label="Next themes">
            <span className="inline-flex">
              <Button
                variant="outline"
                size="icon-sm"
                aria-label="Next themes"
                disabled={atEnd}
                onClick={() => page(1)}
              >
                <IconChevronRight />
              </Button>
            </span>
          </ActionTooltip>
        </div>
      </div>
      <div className="relative">
        <div
          ref={rail}
          onScroll={onScroll}
          className="snap-x snap-proximity scroll-px-1 overflow-x-auto p-1 [scrollbar-color:var(--input)_transparent] [scrollbar-width:thin]"
        >
          <ToggleGroup
            value={[palette]}
            onValueChange={([next]) => next && setPalette(next as Palette)}
            aria-label="Theme"
            className="w-max items-stretch gap-2.5"
          >
            {PALETTES.map((option) => (
              <PaletteCard key={option.id} option={option} mode={resolvedTheme} />
            ))}
          </ToggleGroup>
        </div>
        <span
          aria-hidden="true"
          className={cn(
            "pointer-events-none absolute inset-y-0 left-0 w-7 bg-gradient-to-r from-background to-transparent transition-opacity duration-150",
            atStart ? "opacity-0" : "opacity-100",
          )}
        />
        <span
          aria-hidden="true"
          className={cn(
            "pointer-events-none absolute inset-y-0 right-0 w-7 bg-gradient-to-l from-background to-transparent transition-opacity duration-150",
            atEnd ? "opacity-0" : "opacity-100",
          )}
        />
      </div>
    </div>
  );
}
