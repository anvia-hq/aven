import { IconCode, IconEye, IconZoomIn, IconZoomOut } from "@tabler/icons-react";
import { useMemo, useState } from "react";

import { ActionTooltip } from "@/components/action-tooltip";
import { MarkdownDocument } from "@/components/markdown-document";
import { fileSize } from "@/lib/format";
import { PanelNotice } from "@aven/ui/panel-notice";
import { Button } from "@aven/ui/button";
import { Skeleton } from "@aven/ui/skeleton";
import { useLocalStorage } from "@aven/ui/use-local-storage";

import { baseName, isMarkdownPath, isSvgPath } from "../paths";
import { useHighlightedLines } from "../hooks/use-highlighted-lines";
import { useWorkspaceFile } from "../hooks/use-workspace-file";

type Props = { threadId: string; path: string | null; running: boolean };

const KIB = 1024;
const CHECKERBOARD = {
  backgroundImage:
    "repeating-conic-gradient(color-mix(in oklab, var(--muted) 70%, transparent) 0% 25%, transparent 0% 50%)",
  backgroundSize: "16px 16px",
};

function mediaLabel(mediaType: string) {
  const subtype = mediaType.split("/")[1] ?? "";
  return subtype.replace(/\+xml$/i, "").toUpperCase();
}

function utf8ToBase64(text: string) {
  const bytes = new TextEncoder().encode(text);
  let binary = "";
  const chunk = 0x8000;

  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
  }

  return btoa(binary);
}

export function FileViewer({ threadId, path, running }: Props) {
  const { loaded, file, problem } = useWorkspaceFile(threadId, path, running);

  if (path === null) return <PanelNotice>Pick a file in the tree to read it.</PanelNotice>;

  if (!loaded) return <Skeleton className="size-full rounded-none" />;

  if (problem) return <PanelNotice>{problem}</PanelNotice>;

  if (!file?.available) return <PanelNotice>This thread has no workspace yet.</PanelNotice>;

  if (file.kind === "missing") return <PanelNotice>This file is no longer there.</PanelNotice>;

  if (file.kind === "binary") {
    if (file.mediaType && file.data) {
      return (
        <ImagePreview
          key={path}
          path={path}
          src={`data:${file.mediaType};base64,${file.data}`}
          mediaType={file.mediaType}
          size={file.size}
        />
      );
    }

    if (file.mediaType) {
      return <PanelNotice>Image is too large to preview ({fileSize(file.size)}).</PanelNotice>;
    }

    return (
      <PanelNotice>Binary file, {Math.ceil(file.size / KIB)} KiB. It is not shown.</PanelNotice>
    );
  }

  if (isMarkdownPath(path)) {
    return <Document key={path} path={path} text={file.text} truncated={file.truncated} />;
  }

  if (isSvgPath(path) && !file.truncated) {
    return <SvgDocument key={path} path={path} text={file.text} size={file.size} />;
  }

  return <Lines key={path} path={path} text={file.text} truncated={file.truncated} />;
}

const MARKDOWN_SOURCE_KEY = "aven.file-viewer.markdown-source";
const SVG_SOURCE_KEY = "aven.file-viewer.svg-source";

function SvgDocument({ path, text, size }: { path: string; text: string; size: number }) {
  const [storedSource, setSource] = useLocalStorage(SVG_SOURCE_KEY, false);
  const source = storedSource === true;
  const src = useMemo(() => `data:image/svg+xml;base64,${utf8ToBase64(text)}`, [text]);

  if (source) {
    return (
      <div className="relative size-full">
        <ViewToggle source onToggle={() => setSource(false)} />
        <Lines path={path} text={text} truncated={false} />
      </div>
    );
  }

  return (
    <div className="relative size-full">
      <ViewToggle source={false} onToggle={() => setSource(true)} />
      <ImagePreview path={path} src={src} mediaType="image/svg+xml" size={size} />
    </div>
  );
}

function ImagePreview({
  path,
  src,
  mediaType,
  size,
}: {
  path: string;
  src: string;
  mediaType: string;
  size: number;
}) {
  const [actualSize, setActualSize] = useState(false);
  const [dimensions, setDimensions] = useState<{ width: number; height: number } | null>(null);
  const name = baseName(path);

  return (
    <div className="flex size-full flex-col overflow-hidden">
      <div className="flex min-h-0 flex-1 items-center justify-center overflow-auto p-6">
        <div
          style={CHECKERBOARD}
          className={
            actualSize
              ? "m-auto shrink-0 overflow-hidden rounded-lg border border-border/70"
              : "flex max-h-full max-w-full overflow-hidden rounded-lg border border-border/70"
          }
        >
          <img
            src={src}
            alt={name}
            decoding="async"
            onClick={() => setActualSize((value) => !value)}
            onLoad={(event) => {
              const { naturalWidth, naturalHeight } = event.currentTarget;

              if (naturalWidth > 0 && naturalHeight > 0) {
                setDimensions({ width: naturalWidth, height: naturalHeight });
              }
            }}
            className={
              actualSize
                ? "block max-w-none cursor-zoom-out"
                : "block max-h-full max-w-full cursor-zoom-in object-contain"
            }
          />
        </div>
      </div>
      <div className="flex shrink-0 items-center justify-between gap-3 border-t border-border/60 px-3 py-1.5 text-xs text-muted-foreground tabular-nums">
        <div className="flex min-w-0 items-center gap-2">
          <span>{mediaLabel(mediaType)}</span>
          {dimensions && (
            <span>
              {dimensions.width} × {dimensions.height}
            </span>
          )}
          <span>{fileSize(size)}</span>
        </div>
        <Button
          variant="ghost"
          size="sm"
          className="h-6 gap-1 px-2 text-xs text-muted-foreground hover:text-foreground"
          onClick={() => setActualSize((value) => !value)}
        >
          {actualSize ? <IconZoomOut className="size-3.5" /> : <IconZoomIn className="size-3.5" />}
          {actualSize ? "Fit" : "100%"}
        </Button>
      </div>
    </div>
  );
}

function Document({ path, text, truncated }: { path: string; text: string; truncated: boolean }) {
  const [storedSource, setSource] = useLocalStorage(MARKDOWN_SOURCE_KEY, false);
  const source = storedSource === true;

  if (source) {
    return (
      <div className="relative size-full">
        <ViewToggle source onToggle={() => setSource(false)} />
        <Lines path={path} text={text} truncated={truncated} />
      </div>
    );
  }

  return (
    <div className="relative size-full overflow-auto">
      <ViewToggle source={false} onToggle={() => setSource(true)} />
      <div className="px-6 py-4">
        <MarkdownDocument>{text}</MarkdownDocument>
        {truncated && (
          <p className="mt-4 text-xs text-muted-foreground">
            The file is too large to show in full; the end of it is left out.
          </p>
        )}
      </div>
    </div>
  );
}

function ViewToggle({ source, onToggle }: { source: boolean; onToggle: () => void }) {
  return (
    <ActionTooltip label={source ? "Show rendered preview" : "Show raw source"} side="left">
      <Button
        variant="ghost"
        size="icon-sm"
        className="absolute top-2 right-3 z-10 bg-background/80 backdrop-blur"
        aria-label={source ? "Show the rendered file" : "Show the source"}
        onClick={onToggle}
      >
        {source ? <IconEye /> : <IconCode />}
      </Button>
    </ActionTooltip>
  );
}

function Lines({ path, text, truncated }: { path: string; text: string; truncated: boolean }) {
  const shown = text.replace(/\n$/, "");
  const coloured = useHighlightedLines(shown, path);
  const lines = shown.split("\n");
  return (
    <div className="size-full overflow-auto font-mono text-xs leading-5">
      <div className="flex w-max min-w-full flex-col py-2">
        {lines.map((line, index) => (
          <div key={index} className="flex">
            <span className="w-12 shrink-0 select-none pr-3 text-right text-muted-foreground/60">
              {index + 1}
            </span>
            <span className="whitespace-pre pr-4">
              {coloured?.[index]
                ? coloured[index].map((token, at) => (
                    <span
                      key={at}
                      style={token.htmlStyle}
                      className="text-(--shiki-light) dark:text-(--shiki-dark)"
                    >
                      {token.content}
                    </span>
                  ))
                : line}
            </span>
          </div>
        ))}
        {truncated && (
          <p className="px-4 py-2 font-sans text-muted-foreground">
            The file is too large to show in full; the end of it is left out.
          </p>
        )}
      </div>
    </div>
  );
}
