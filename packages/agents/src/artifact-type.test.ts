import { describe, expect, test } from "bun:test";

import { artifactType, documentType, videoType } from "./artifact-type";

const bytes = (...parts: (number[] | string)[]) =>
  new Uint8Array(
    parts.flatMap((part) =>
      typeof part === "string" ? [...part].map((char) => char.charCodeAt(0)) : part,
    ),
  );

describe("artifactType", () => {
  test("knows an MP4 by its ftyp box and a WebM by its document type", () => {
    expect(videoType(bytes([0, 0, 0, 0x18], "ftypmp42"))).toBe("video/mp4");
    expect(videoType(bytes([0x1a, 0x45, 0xdf, 0xa3, 0x9f, 0x42, 0x82, 0x84], "webm"))).toBe(
      "video/webm",
    );
  });

  test("does not take an HEIC or AVIF image or an M4A recording for a video, though they start like an MP4", () => {
    for (const brand of ["heic", "avif", "M4A "]) {
      expect(videoType(bytes([0, 0, 0, 0x18], "ftyp", brand))).toBeNull();
    }
    expect(videoType(bytes([0, 0, 0, 0x18], "ftyp", "isom"))).toBe("video/mp4");
  });

  test("does not take a Matroska file that is not WebM, or a text file, for a video", () => {
    expect(
      videoType(bytes([0x1a, 0x45, 0xdf, 0xa3, 0x9f, 0x42, 0x82, 0x88], "matroska")),
    ).toBeNull();
    expect(videoType(bytes("<svg onload='alert(1)'/>"))).toBeNull();
  });

  test("still knows the images and refuses HTML pages", () => {
    expect(artifactType(bytes([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))).toBe("image/png");
    expect(artifactType(bytes("plain text"))).toBeNull();
    expect(artifactType(bytes("<!doctype html><html><body>hi</body></html>"))).toBeNull();
  });
});

describe("documentType", () => {
  test("knows a PDF by its header whatever it is called", () => {
    expect(documentType(bytes("%PDF-1.7\n"), "report.bin")).toBe("application/pdf");
  });

  test("takes the type of text from its extension and refuses what is not text", () => {
    expect(documentType(bytes("# Title"), "notes.md")).toBe("text/markdown");
    expect(documentType(bytes("a,b"), "table.CSV")).toBe("text/csv");
    expect(documentType(bytes("hello"), "a.txt")).toBe("text/plain");
    expect(documentType(bytes("hello"), "a.exe")).toBeNull();
    expect(documentType(bytes("a", [0], "b"), "a.txt")).toBeNull();
    expect(documentType(new Uint8Array([0xff, 0xfe, 0xfd]), "a.txt")).toBeNull();
  });
});
