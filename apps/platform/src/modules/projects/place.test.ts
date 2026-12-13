import { describe, expect, test } from "bun:test";

import { projectDetail, repositoryDetail } from "./place";

describe("repositoryDetail", () => {
  test("returns only the owner when the repository name matches the label", () => {
    expect(repositoryDetail("aven", "anvia-hq/aven")).toBe("anvia-hq");
    expect(repositoryDetail("Aven", "anvia-hq/aven")).toBe("anvia-hq");
  });

  test("returns the full owner/repo when the label differs", () => {
    expect(repositoryDetail("Platform", "anvia-hq/aven")).toBe("anvia-hq/aven");
  });

  test("returns empty string without a slash", () => {
    expect(repositoryDetail("aven", "aven")).toBe("");
  });
});

describe("projectDetail", () => {
  test("shortens matching repository names to the owner", () => {
    expect(projectDetail({ name: "aven", repoFullName: "anvia-hq/aven", directory: null })).toBe(
      "anvia-hq",
    );
  });

  test("shows the last two parent segments when directory tail matches the project name", () => {
    expect(
      projectDetail({
        name: "aven",
        repoFullName: null,
        directory: "/Users/me/work/anvia-hq/aven",
      }),
    ).toBe("work/anvia-hq");
  });

  test("falls back to the directory path for a root-level folder matching the project name", () => {
    expect(projectDetail({ name: "app", repoFullName: null, directory: "/app" })).toBe("/app");
  });
});
