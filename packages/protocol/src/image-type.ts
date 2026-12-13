import type { ImageDimensions } from "./types";

export const IMAGE_MEDIA_TYPES = ["image/png", "image/jpeg", "image/gif", "image/webp"] as const;

export const IMAGE_EXTENSIONS: Record<(typeof IMAGE_MEDIA_TYPES)[number], string> = {
  "image/png": "png",
  "image/jpeg": "jpg",
  "image/gif": "gif",
  "image/webp": "webp",
};

const HEADER_BASE64_CHARS = 48;

const JPEG_HEADER_BASE64_CHARS = 87_384;

function matches(bytes: Uint8Array, offset: number, signature: readonly number[]) {
  if (bytes.length < offset + signature.length) return false;

  return signature.every((byte, index) => bytes[offset + index] === byte);
}

export function imageType(bytes: Uint8Array) {
  if (matches(bytes, 0, [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) return "image/png";

  if (matches(bytes, 0, [0xff, 0xd8, 0xff])) return "image/jpeg";

  if (matches(bytes, 0, [0x47, 0x49, 0x46, 0x38])) return "image/gif";

  if (matches(bytes, 0, [0x52, 0x49, 0x46, 0x46]) && matches(bytes, 8, [0x57, 0x45, 0x42, 0x50])) {
    return "image/webp";
  }

  return null;
}

export function imageDimensions(
  bytes: Uint8Array,
  mediaType?: string,
): ImageDimensions | undefined {
  const detected = mediaType || imageType(bytes);

  if (!detected) return undefined;

  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);

  if (detected === "image/png" && bytes.length >= 24) {
    return { width: view.getUint32(16), height: view.getUint32(20) };
  }

  if (detected === "image/gif" && bytes.length >= 10) {
    return { width: view.getUint16(6, true), height: view.getUint16(8, true) };
  }

  if (detected === "image/webp" && bytes.length >= 25) {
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

  if (detected === "image/jpeg" && bytes.length >= 4) {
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

function decodeBase64(encoded: string): Uint8Array | undefined {
  try {
    const binary = atob(encoded);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i += 1) {
      bytes[i] = binary.charCodeAt(i);
    }
    return bytes;
  } catch {
    return undefined;
  }
}

function decodeBase64Prefix(encoded: string, maxChars: number): Uint8Array | undefined {
  const sample = encoded.slice(0, maxChars).replace(/\s+/g, "");
  const aligned = sample.slice(0, sample.length - (sample.length % 4));

  if (!aligned) return undefined;

  return decodeBase64(aligned);
}

export function base64ImageDimensions(
  base64: string,
  mediaType?: string,
): ImageDimensions | undefined {
  const prefix = decodeBase64Prefix(base64, HEADER_BASE64_CHARS);

  if (!prefix) return undefined;

  const detected = mediaType || imageType(prefix);

  if (!detected) return undefined;

  if (detected !== "image/jpeg") return imageDimensions(prefix, detected);

  const jpegPrefix = decodeBase64Prefix(base64, JPEG_HEADER_BASE64_CHARS);
  const fromPrefix = jpegPrefix ? imageDimensions(jpegPrefix, detected) : undefined;

  if (fromPrefix) return fromPrefix;

  if (base64.length <= JPEG_HEADER_BASE64_CHARS) return undefined;

  const full = decodeBase64(base64.replace(/\s+/g, ""));
  return full ? imageDimensions(full, detected) : undefined;
}
