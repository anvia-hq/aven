import {
  HTML_PREVIEW_THEME_VAR_KEYS,
  prepareHtmlPreviewDocument,
} from "@aven/generative-ui/html-document";
import {
  IconAspectRatio,
  IconCode,
  IconCopy,
  IconDeviceDesktop,
  IconDeviceMobile,
} from "@tabler/icons-react";
import { Button } from "@aven/ui/button";
import { copyToClipboard } from "@aven/ui/clipboard";
import { toast } from "@aven/ui/toast";
import { cn } from "cn";
import { useEffect, useMemo, useRef, useState } from "react";

import { useGenerativeUiHost } from "../hooks/use-generative-ui-host";

const MIN_FRAME_HEIGHT = 56;
const MAX_FRAME_HEIGHT = 760;
const DESKTOP_CANVAS_WIDTH = 1200;
const MOBILE_CANVAS_WIDTH = 390;
const MAX_BRIDGE_PROMPT_CHARS = 4000;
const BRIDGE_SEND_COOLDOWN_MS = 500;

function readHostTheme(): { dark: boolean; vars: Record<string, string> } {
  if (typeof document === "undefined") return { dark: false, vars: {} };

  const root = document.documentElement;
  const computed = getComputedStyle(root);
  const vars: Record<string, string> = {};

  for (const key of HTML_PREVIEW_THEME_VAR_KEYS) {
    const val = computed.getPropertyValue(`--${key}`).trim();

    if (val) vars[key] = val;
  }

  return {
    dark: root.classList.contains("dark"),
    vars,
  };
}

function makePreviewToken(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID();
  }

  return `aven-preview-${Math.random().toString(36).slice(2)}`;
}

export function HtmlPreviewFrame({
  html,
  title,
  caption,
  initialHeight,
  embedded = false,
}: {
  html: string;
  title?: string;
  caption?: string;
  initialHeight?: number;
  embedded?: boolean;
}) {
  const host = useGenerativeUiHost();
  const containerRef = useRef<HTMLDivElement>(null);
  const iframeRef = useRef<HTMLIFrameElement>(null);
  const lastSendAtRef = useRef(0);
  const [token] = useState(makePreviewToken);
  const [containerWidth, setContainerWidth] = useState(0);
  const [measuredHeight, setMeasuredHeight] = useState<number>(initialHeight ?? 140);
  const [autoCanvasWidth, setAutoCanvasWidth] = useState<number | null>(null);
  const [viewport, setViewport] = useState<"auto" | "desktop" | "mobile">("auto");
  const [showSource, setShowSource] = useState(false);

  const srcDoc = useMemo(() => {
    const { dark, vars } = readHostTheme();
    return prepareHtmlPreviewDocument({
      html,
      token,
      dark,
      themeVars: vars,
    });
  }, [html, token]);

  useEffect(() => {
    setAutoCanvasWidth(null);

    if (initialHeight !== undefined) setMeasuredHeight(initialHeight);
  }, [html, initialHeight]);

  useEffect(() => {
    const node = containerRef.current;

    if (!node || typeof ResizeObserver === "undefined") return;

    const update = () => {
      const next = Math.floor(node.getBoundingClientRect().width);

      if (next > 0) setContainerWidth(next);
    };

    update();
    const observer = new ResizeObserver(update);
    observer.observe(node);
    return () => {
      observer.disconnect();
    };
  }, [showSource]);

  useEffect(() => {
    const onMessage = (event: MessageEvent) => {
      const iframeWindow = iframeRef.current?.contentWindow;

      if (!iframeWindow || event.source !== iframeWindow || event.origin !== "null") return;

      const data = event.data as Record<string, unknown> | null;

      if (!data || typeof data !== "object" || data.token !== token) return;

      if (
        data.type === "aven:resize" &&
        typeof data.height === "number" &&
        Number.isFinite(data.height)
      ) {
        const clamped = Math.min(
          MAX_FRAME_HEIGHT,
          Math.max(MIN_FRAME_HEIGHT, Math.ceil(data.height)),
        );
        setMeasuredHeight(clamped);

        const scrollWidth =
          typeof data.scrollWidth === "number" && Number.isFinite(data.scrollWidth)
            ? Math.ceil(data.scrollWidth)
            : 0;
        const innerWidth =
          typeof data.innerWidth === "number" && Number.isFinite(data.innerWidth)
            ? Math.ceil(data.innerWidth)
            : 0;

        if (viewport === "auto" && scrollWidth > innerWidth + 4 && innerWidth > 0) {
          const needed = Math.min(1360, Math.max(DESKTOP_CANVAS_WIDTH, scrollWidth + 40));
          setAutoCanvasWidth((prev) => (prev !== null && prev >= needed ? prev : needed));
        }

        return;
      }

      if (data.type === "aven:send_message" && typeof data.prompt === "string") {
        if (
          typeof navigator !== "undefined" &&
          "userActivation" in navigator &&
          !navigator.userActivation.isActive
        ) {
          return;
        }

        const now = Date.now();

        if (now - lastSendAtRef.current < BRIDGE_SEND_COOLDOWN_MS) return;

        const trimmed = data.prompt.trim();

        if (
          trimmed &&
          trimmed.length <= MAX_BRIDGE_PROMPT_CHARS &&
          host.canInteract &&
          host.onSendMessage
        ) {
          lastSendAtRef.current = now;
          void host.onSendMessage(trimmed);
        }
      }
    };

    window.addEventListener("message", onMessage);
    return () => {
      window.removeEventListener("message", onMessage);
    };
  }, [host, token, viewport]);

  useEffect(() => {
    if (typeof document === "undefined" || typeof MutationObserver === "undefined") return;

    const pushTheme = () => {
      const target = iframeRef.current?.contentWindow;

      if (!target) return;

      const { dark, vars } = readHostTheme();
      target.postMessage({ type: "aven:theme", token, dark, vars }, "*");
    };

    const observer = new MutationObserver(pushTheme);
    observer.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ["class", "data-theme", "style"],
    });
    return () => {
      observer.disconnect();
    };
  }, [token]);

  const copyHtml = () => {
    void copyToClipboard(html).then((copied) => {
      if (copied) toast.add({ title: "Copied HTML", type: "success" });
    });
  };

  let virtualWidth: number | null = null;

  if (viewport === "desktop") {
    virtualWidth = DESKTOP_CANVAS_WIDTH;
  } else if (viewport === "auto" && autoCanvasWidth !== null) {
    virtualWidth = autoCanvasWidth;
  }

  const shouldScale = virtualWidth !== null && containerWidth > 0 && virtualWidth > containerWidth;
  const scale = shouldScale && virtualWidth !== null ? containerWidth / virtualWidth : 1;
  const visualHeight = Math.ceil(measuredHeight * scale);

  const controls = (
    <div className="flex items-center gap-0.5">
      {!showSource && (
        <>
          <Button
            type="button"
            size="icon-xs"
            variant={viewport === "auto" ? "secondary" : "ghost"}
            aria-label="Fit width"
            aria-pressed={viewport === "auto"}
            onClick={() => setViewport("auto")}
          >
            <IconAspectRatio className="size-3.5" />
          </Button>
          <Button
            type="button"
            size="icon-xs"
            variant={viewport === "desktop" ? "secondary" : "ghost"}
            aria-label="Desktop width (1200px)"
            aria-pressed={viewport === "desktop"}
            onClick={() => setViewport("desktop")}
          >
            <IconDeviceDesktop className="size-3.5" />
          </Button>
          <Button
            type="button"
            size="icon-xs"
            variant={viewport === "mobile" ? "secondary" : "ghost"}
            aria-label="Mobile width (390px)"
            aria-pressed={viewport === "mobile"}
            onClick={() => setViewport("mobile")}
          >
            <IconDeviceMobile className="size-3.5" />
          </Button>
        </>
      )}
      <Button
        type="button"
        size="icon-xs"
        variant={showSource ? "secondary" : "ghost"}
        aria-label={showSource ? "Show preview" : "Show HTML source"}
        aria-pressed={showSource}
        onClick={() => setShowSource((prev) => !prev)}
      >
        <IconCode className="size-3.5" />
      </Button>
      <Button
        type="button"
        size="icon-xs"
        variant="ghost"
        aria-label="Copy HTML"
        onClick={copyHtml}
      >
        <IconCopy className="size-3.5" />
      </Button>
    </div>
  );

  let iframeStyle: React.CSSProperties = { width: "100%", height: measuredHeight };

  if (viewport === "mobile") {
    iframeStyle = { width: MOBILE_CANVAS_WIDTH, height: measuredHeight };
  } else if (shouldScale && virtualWidth !== null) {
    iframeStyle = {
      width: virtualWidth,
      height: measuredHeight,
      transform: `scale(${scale})`,
      transformOrigin: "top left",
    };
  }

  const frameBody = showSource ? (
    <pre className="max-h-96 overflow-auto rounded-md border bg-muted/40 p-3 font-mono text-xs text-foreground">
      <code>{html}</code>
    </pre>
  ) : (
    <div
      ref={containerRef}
      className={cn(
        "relative w-full overflow-hidden rounded-md",
        viewport === "mobile" && "flex justify-center bg-muted/30 py-3",
      )}
      style={viewport === "mobile" ? undefined : { height: visualHeight }}
    >
      <iframe
        ref={iframeRef}
        title={title ?? "Interactive preview"}
        sandbox="allow-scripts"
        referrerPolicy="no-referrer"
        srcDoc={srcDoc}
        style={iframeStyle}
        className={cn(
          "block border-0 bg-transparent",
          viewport === "mobile" &&
            "max-w-full rounded-md border border-border bg-background shadow-xs",
        )}
      />
    </div>
  );

  if (embedded) {
    return (
      <div
        className="group relative overflow-hidden rounded-md border bg-card/70"
        data-ui-component="html-preview"
      >
        <div className="absolute top-2 right-2 z-10 rounded-md border bg-background/85 p-0.5 opacity-0 shadow-xs backdrop-blur-xs transition-opacity group-hover:opacity-100 focus-within:opacity-100">
          {controls}
        </div>
        {frameBody}
      </div>
    );
  }

  return (
    <figure
      className="group relative flex min-w-0 flex-col gap-2.5 rounded-lg border bg-card/70 p-3.5"
      data-ui-component="html-preview"
    >
      {title ? (
        <div className="flex flex-wrap items-center justify-between gap-2">
          <figcaption className="text-sm font-semibold text-foreground">{title}</figcaption>
          {controls}
        </div>
      ) : (
        <div className="absolute top-2.5 right-2.5 z-10 rounded-md border bg-background/85 p-0.5 opacity-0 shadow-xs backdrop-blur-xs transition-opacity group-hover:opacity-100 focus-within:opacity-100">
          {controls}
        </div>
      )}
      {frameBody}
      {caption && <p className="text-xs text-muted-foreground">{caption}</p>}
    </figure>
  );
}
