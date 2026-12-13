import { describe, expect, test } from "bun:test";

import { filledSticks } from "./metric-sticks";

describe("filledSticks", () => {
  test("lights no sticks when the load is unknown or zero", () => {
    expect(filledSticks(null, 24)).toBe(0);
    expect(filledSticks(0, 24)).toBe(0);
  });

  test("lights at least one stick for any positive load and scales to full", () => {
    expect(filledSticks(1, 24)).toBe(1);
    expect(filledSticks(50, 24)).toBe(12);
    expect(filledSticks(100, 24)).toBe(24);
  });

  test("clamps values outside 0 to 100", () => {
    expect(filledSticks(-10, 24)).toBe(0);
    expect(filledSticks(140, 24)).toBe(24);
  });
});
