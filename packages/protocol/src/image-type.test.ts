import { describe, expect, test } from "bun:test";

import { base64ImageDimensions, imageDimensions, imageType } from "./image-type";

function pngHeader(width: number, height: number) {
  const bytes = new Uint8Array(24);
  bytes.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a], 0);
  const view = new DataView(bytes.buffer);
  view.setUint32(16, width);
  view.setUint32(20, height);
  return bytes;
}

function gifHeader(width: number, height: number) {
  const bytes = new Uint8Array(10);
  bytes.set(new TextEncoder().encode("GIF89a"), 0);
  const view = new DataView(bytes.buffer);
  view.setUint16(6, width, true);
  view.setUint16(8, height, true);
  return bytes;
}

function jpegWithAppSegment(width: number, height: number) {
  const bytes = new Uint8Array(2 + 12 + 9);
  const view = new DataView(bytes.buffer);
  bytes[0] = 0xff;
  bytes[1] = 0xd8;
  bytes[2] = 0xff;
  bytes[3] = 0xe1;
  view.setUint16(4, 10);
  bytes[14] = 0xff;
  bytes[15] = 0xc0;
  view.setUint16(16, 7);
  view.setUint16(19, height);
  view.setUint16(21, width);
  return bytes;
}

describe("imageType", () => {
  test("detects PNG, JPEG, GIF, and WEBP signatures", () => {
    expect(imageType(new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00]))).toBe(
      "image/png",
    );
    expect(imageType(new Uint8Array([0xff, 0xd8, 0xff, 0xe0]))).toBe("image/jpeg");
    expect(imageType(new TextEncoder().encode("GIF89a"))).toBe("image/gif");
    expect(imageType(new TextEncoder().encode("RIFF\x00\x00\x00\x00WEBP"))).toBe("image/webp");
  });

  test("returns null for short buffers, plain text, and non-WEBP RIFF files", () => {
    expect(imageType(new Uint8Array())).toBeNull();
    expect(imageType(new Uint8Array([0x89, 0x50, 0x4e]))).toBeNull();
    expect(imageType(new TextEncoder().encode("hello world"))).toBeNull();
    expect(imageType(new TextEncoder().encode("RIFF\x00\x00\x00\x00WAVE"))).toBeNull();
    expect(imageType(new TextEncoder().encode("RIFF\x00\x00\x00\x00WEB"))).toBeNull();
  });
});

describe("imageDimensions", () => {
  test("reads PNG, GIF, and JPEG dimensions from bytes and base64", () => {
    const png = pngHeader(1280, 7677);
    expect(imageDimensions(png, "image/png")).toEqual({ width: 1280, height: 7677 });
    expect(base64ImageDimensions(Buffer.from(png).toString("base64"), "image/png")).toEqual({
      width: 1280,
      height: 7677,
    });
    expect(base64ImageDimensions(Buffer.from(png).toString("base64"))).toEqual({
      width: 1280,
      height: 7677,
    });

    const gif = gifHeader(320, 240);
    expect(base64ImageDimensions(Buffer.from(gif).toString("base64"), "image/gif")).toEqual({
      width: 320,
      height: 240,
    });

    const jpeg = jpegWithAppSegment(1440, 3600);
    expect(base64ImageDimensions(Buffer.from(jpeg).toString("base64"), "image/jpeg")).toEqual({
      width: 1440,
      height: 3600,
    });
  });

  test("returns undefined for invalid base64 or unrecognized image bytes", () => {
    expect(base64ImageDimensions("not valid base64!!!", "image/png")).toBeUndefined();
    expect(base64ImageDimensions(Buffer.from("plain text").toString("base64"))).toBeUndefined();
  });
});
