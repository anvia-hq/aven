import { describe, expect, test } from "bun:test";

import {
  DEFAULT_BRANCH_PREFIX,
  normalizeBranchPrefix,
  parseBranchPrefix,
  threadBranch,
} from "./thread-branch";

describe("threadBranch and branch prefix", () => {
  test("falls back to the default aven prefix when unset or blank", () => {
    expect(DEFAULT_BRANCH_PREFIX).toBe("aven");
    expect(threadBranch("f7eed298-1234-4567-89ab-cdef01234567")).toBe("aven/f7eed298");
    expect(threadBranch("f7eed298-1234-4567-89ab-cdef01234567", null)).toBe("aven/f7eed298");
    expect(threadBranch("f7eed298-1234-4567-89ab-cdef01234567", "  ")).toBe("aven/f7eed298");
  });

  test("normalizes leading and trailing slashes and formats custom prefixes", () => {
    expect(normalizeBranchPrefix(" /feat/indra/ ")).toBe("feat/indra");
    expect(threadBranch("f7eed298-1234-4567-89ab-cdef01234567", "feat/")).toBe("feat/f7eed298");
    expect(threadBranch("f7eed298-1234-4567-89ab-cdef01234567", "team/indra")).toBe(
      "team/indra/f7eed298",
    );
  });

  test("validates git-safe branch prefixes and rejects unsafe characters", () => {
    expect(parseBranchPrefix("feat")).toBe("feat");
    expect(parseBranchPrefix("indra/dev_1.0-alpha")).toBe("indra/dev_1.0-alpha");
    expect(parseBranchPrefix("/feat/")).toBe("feat");

    expect(parseBranchPrefix("")).toBeNull();
    expect(parseBranchPrefix("/ /")).toBeNull();
    expect(parseBranchPrefix("feat..bad")).toBeNull();
    expect(parseBranchPrefix("feat//bad")).toBeNull();
    expect(parseBranchPrefix("feat.lock")).toBeNull();
    expect(parseBranchPrefix("feat.LOCK")).toBeNull();
    expect(parseBranchPrefix("-leading-dash")).toBeNull();
    expect(parseBranchPrefix("has space")).toBeNull();
    expect(parseBranchPrefix("bad~ref")).toBeNull();
    expect(parseBranchPrefix("a".repeat(41))).toBeNull();

    expect(threadBranch("f7eed298-1234-4567-89ab-cdef01234567", "-bad")).toBe("aven/f7eed298");
    expect(threadBranch("f7eed298-1234-4567-89ab-cdef01234567", "feat..bad")).toBe("aven/f7eed298");
    expect(threadBranch("f7eed298-1234-4567-89ab-cdef01234567", "/ /")).toBe("aven/f7eed298");
  });
});
