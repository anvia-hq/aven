import { createTool } from "@anvia/core";
import { ToolOutput } from "@anvia/core/tool";
import { VIEW_IMAGE_TOOL_NAME } from "@aven/protocol/events";
import { imageType } from "@aven/protocol/image-type";
import { z } from "zod";

import type { ImageFiles } from "./types";

export const MAX_VIEW_IMAGE_BYTES = 5 * 1024 * 1024;

const imagePath = z
  .string()
  .min(1)
  .describe("The image file inside the workspace (relative, or an absolute path inside it).");

export function createViewImageRefusal(modelId: string | undefined) {
  const model = modelId ?? "The model of this run";

  return createTool({
    name: VIEW_IMAGE_TOOL_NAME,
    description: `${model} cannot be shown images, so this tool cannot open one: tell the person that this run's model cannot see images, and that they can switch to a model that takes image input (Claude, GPT or Gemini) to look at pictures. show_artifact still puts an image in front of the person.`,
    inputSchema: z.object({ path: imagePath }),
    async handler({ path }) {
      throw new Error(
        `${model} cannot be shown images, so ${path} never reaches it. Tell the person that this run's model cannot see images, and that they can switch to a model that takes image input (Claude, GPT or Gemini) to look at pictures.`,
      );
    },
  });
}

function imageDimensions(
  bytes: Uint8Array,
  mediaType: string,
): { width: number; height: number } | undefined {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);

  if (mediaType === "image/png" && bytes.length >= 24) {
    return { width: view.getUint32(16), height: view.getUint32(20) };
  }

  if (mediaType === "image/gif" && bytes.length >= 10) {
    return { width: view.getUint16(6, true), height: view.getUint16(8, true) };
  }

  if (mediaType === "image/webp" && bytes.length >= 25) {
    const chunk = new TextDecoder("ascii").decode(bytes.subarray(12, 16));

    if (chunk === "VP8X" && bytes.length >= 30) {
      const width = 1 + (bytes[24]! | (bytes[25]! << 8) | (bytes[26]! << 16));
      const height = 1 + (bytes[27]! | (bytes[28]! << 8) | (bytes[29]! << 16));
      return { width, height };
    }

    if (chunk === "VP8 " && bytes.length >= 30) {
      return {
        width: view.getUint16(26, true) & 0x3fff,
        height: view.getUint16(28, true) & 0x3fff,
      };
    }

    if (chunk === "VP8L") {
      const bits = view.getUint32(21, true);
      return { width: 1 + (bits & 0x3fff), height: 1 + ((bits >> 14) & 0x3fff) };
    }
  }

  if (mediaType === "image/jpeg" && bytes.length >= 4) {
    let offset = 2;
    while (offset + 2 <= bytes.length) {
      if (bytes[offset] !== 0xff) break;

      while (offset < bytes.length && bytes[offset] === 0xff) offset += 1;

      if (offset >= bytes.length) break;

      const marker = bytes[offset]!;
      offset += 1;

      if (marker === 0xd9 || marker === 0xda) break;

      if (marker === 0x01 || (marker >= 0xd0 && marker <= 0xd8)) continue;

      if (offset + 2 > bytes.length) break;

      const len = view.getUint16(offset);

      if (len < 2 || offset + len > bytes.length) break;

      if (
        marker >= 0xc0 &&
        marker <= 0xcf &&
        marker !== 0xc4 &&
        marker !== 0xc8 &&
        marker !== 0xcc
      ) {
        if (offset + 7 > bytes.length) break;

        return { height: view.getUint16(offset + 3), width: view.getUint16(offset + 5) };
      }

      offset += len;
    }
  }

  return undefined;
}

export function createViewImageTool(files: ImageFiles) {
  return createTool({
    name: VIEW_IMAGE_TOOL_NAME,
    description: `Look at an image file inside the workspace: a PNG, JPEG, GIF or WebP of up to 5 MiB, such as a screenshot you took, a chart you plotted or a design mockup (images the user attached to a message are already shown to you directly; to inspect another image outside the workspace, copy it into the workspace first). read_file cannot open images; this returns the picture itself so you can see it. It only lets you see the image; to put it in front of the user, call show_artifact.`,
    inputSchema: z.object({ path: imagePath }),
    async handler({ path }, context) {
      const bytes = await files.readFile({ path, abortSignal: context?.abortSignal });
      const mediaType = imageType(bytes);

      if (!mediaType) throw new Error(`${path} is not a PNG, JPEG, GIF or WebP image`);

      if (bytes.length > MAX_VIEW_IMAGE_BYTES) {
        throw new Error(
          `${path} is ${bytes.length} bytes; images up to ${MAX_VIEW_IMAGE_BYTES / 1024 / 1024} MiB can be viewed`,
        );
      }

      const dims = imageDimensions(bytes, mediaType);
      const sizeText = dims
        ? `${dims.width}x${dims.height}, ${bytes.length} bytes`
        : `${bytes.length} bytes`;
      return ToolOutput.content([
        { type: "text", text: `${path} (${mediaType}, ${sizeText})` },
        {
          type: "file",
          data: { type: "data", data: Buffer.from(bytes).toString("base64") },
          mediaType,
          filename: path.split("/").pop() || "image",
        },
      ]);
    },
  });
}
