import { createTool } from "@anvia/core";
import { MAX_ARTIFACTS_PER_CALL, SHOW_ARTIFACT_TOOL_NAME } from "@aven/protocol/events";
import { z } from "zod";

import { artifactType } from "../artifact-type";
import { MAX_IMAGE_BYTES, MAX_VIDEO_BYTES, saveCheckedFile } from "../internal/save-file";
import { errorMessage } from "../values";
import type { BotFiles } from "../types";
import type { ShownArtifacts } from "./types";
import type { ToolArtifact } from "@aven/protocol/types";

export { MAX_IMAGE_BYTES, MAX_VIDEO_BYTES };

function kindOf(mediaType: string) {
  return mediaType.startsWith("video/") ? "videos" : "images";
}

const itemSchema = z.object({
  path: z
    .string()
    .min(1)
    .describe("The file inside the workspace (relative, or an absolute path inside it)."),
  caption: z.string().max(500).optional().describe("A short line shown under it."),
});

export function createShowArtifactTool(
  files: BotFiles,
  onShown?: (artifacts: ToolArtifact[], text: string) => void,
) {
  const show = async (
    { path, caption }: z.infer<typeof itemSchema>,
    abortSignal?: AbortSignal,
  ): Promise<ToolArtifact> => {
    const { name, mediaType, size } = await saveCheckedFile(files, {
      path,
      abortSignal,
      sniff: (bytes) => artifactType(bytes),
      unsupportedError: (filePath) => `${filePath} is not a PNG, JPEG, GIF, WebP, MP4 or WebM file`,
      tooLargeError: (filePath, bytes, type, limit) =>
        `${filePath} is ${bytes} bytes; ${kindOf(type)} up to ${limit / 1024 / 1024} MiB can be shown`,
    });
    const artifact: ToolArtifact = { name, mediaType, size };

    if (caption) artifact.caption = caption;

    return artifact;
  };

  return createTool({
    name: SHOW_ARTIFACT_TOOL_NAME,
    description: `Show the user files from this machine in the conversation: images (PNG, JPEG, GIF or WebP, up to 8 MiB each) and videos (MP4 or WebM, up to 10 MiB each), such as a chart you plotted, a screenshot or a short screen recording. Give every file you want shown in one call, up to ${MAX_ARTIFACTS_PER_CALL}: several appear together as a grid. Save the files first; for interactive UI, charts, tables, diagrams or custom visuals use the generative UI tools instead.`,
    inputSchema: z.object({
      items: z
        .array(itemSchema)
        .min(1)
        .max(MAX_ARTIFACTS_PER_CALL)
        .describe("The files to show, in the order to show them."),
    }),
    async handler({ items }, context) {
      const shown: ShownArtifacts = { artifacts: [], paths: [], failed: [] };
      for (const item of items) {
        try {
          shown.artifacts.push(await show(item, context?.abortSignal));
          shown.paths.push(item.path);
        } catch (error) {
          context?.abortSignal?.throwIfAborted();
          shown.failed.push({ path: item.path, error: errorMessage(error) });
        }
      }

      if (shown.artifacts.length === 0) {
        if (shown.failed.length === 1) throw new Error(shown.failed[0]!.error);

        const all = shown.failed.map((f) => `${f.path}: ${f.error}`).join("; ");
        throw new Error(`All ${shown.failed.length} files failed: ${all}`);
      }

      const shownList = shown.paths.map((filePath, index) => {
        const artifact = shown.artifacts[index];

        if (!artifact) return filePath;

        const meta = artifact.size
          ? `${artifact.mediaType}, ${artifact.size} bytes`
          : artifact.mediaType;
        return `${filePath} (${meta})`;
      });
      const lines = [`Showed ${shownList.join(", ")}.`];
      for (const failure of shown.failed) lines.push(`Failed (${failure.path}): ${failure.error}`);
      const text = lines.join("\n");
      onShown?.(shown.artifacts, text);
      return text;
    },
  });
}
