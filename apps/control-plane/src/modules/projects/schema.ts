import { COMPACTION_MODES, COMPACT_TOKENS } from "@aven/protocol/compaction";
import { CLOUD_MACHINE_SIZE_ID } from "@aven/protocol/runtimes";
import { z } from "zod";

export const projectParams = z.object({ id: z.uuid() });

export const addFolderBody = z.object({
  runtimeId: z.uuid(),
  path: z
    .string()
    .min(1)
    .max(1024)
    .refine((path) => !path.includes("\0")),
  name: z.string().trim().min(1).max(200).optional(),
});

export const addRepositoryBody = z.object({
  runtimeId: z.uuid(),
  repository: z.string().trim().min(1).max(500),
  name: z.string().trim().min(1).max(200).optional(),
});

export const addGithubRepositoryBody = z.object({
  installationId: z.uuid(),
  repository: z
    .string()
    .trim()
    .regex(/^[\w.-]+\/[\w.-]+$/),
  name: z.string().trim().min(1).max(200).optional(),
});

export const addNewGithubRepositoryBody = z.object({
  installationId: z.uuid(),
  name: z
    .string()
    .trim()
    .min(1)
    .max(100)
    .regex(/^[A-Za-z0-9._-]+$/, "not a GitHub repository name")
    .refine((name) => /[A-Za-z0-9]/.test(name), "not a GitHub repository name"),
  private: z.boolean().default(true),
});

export type AddNewGithubRepositoryBody = z.infer<typeof addNewGithubRepositoryBody>;

export type AddGithubRepositoryBody = z.infer<typeof addGithubRepositoryBody>;

export const folderQuery = z.object({
  path: z
    .string()
    .max(1024)
    .refine(
      (path) => path === "" || path.split("/").every((part) => part !== "" && !/^\.+$/.test(part)),
    )
    .refine((path) => !path.includes("\0"))
    .default(""),
});

const day = z.iso.date().transform((value) => `${value}T00:00:00Z`);
export const commitsQuery = z.object({
  page: z.coerce.number().int().min(1).max(10_000).default(1),
  author: z
    .string()
    .regex(/^[\w.@+-]{1,100}$/)
    .optional(),
  since: day.optional(),
  until: day.optional(),
  path: z
    .string()
    .min(1)
    .max(1024)
    .refine(
      (path) =>
        !path.includes("\0") && path.split("/").every((part) => part !== "" && !/^\.+$/.test(part)),
    )
    .optional(),
  branch: z
    .string()
    .regex(/^[\w./-]{1,200}$/)
    .refine((name) => !name.includes(".."))
    .optional(),
});

const login = z.string().regex(/^[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})$/);
export const trackedQuery = z.object({
  state: z.enum(["open", "closed", "merged", "all"]).default("open"),
  page: z.coerce.number().int().min(1).max(100).default(1),
  author: login.optional(),
  reviewRequested: login.optional(),
  review: z.enum(["required", "approved", "changes_requested"]).optional(),
  checks: z.enum(["success", "failure", "pending"]).optional(),
  label: z.string().trim().min(1).max(50).optional(),
  draft: z
    .enum(["true", "false"])
    .transform((value) => value === "true")
    .optional(),
  staleDays: z.coerce.number().int().min(1).max(365).optional(),
  text: z.string().trim().min(1).max(100).optional(),
  sort: z.enum(["updated", "oldest", "created", "comments"]).optional(),
});

export const pullParams = z.object({
  id: z.uuid(),
  number: z.coerce.number().int().min(1).max(10_000_000),
});

export const commitParams = z.object({ id: z.uuid(), sha: z.string().regex(/^[0-9a-f]{7,40}$/) });

export const updateProjectBody = z
  .object({
    runtimeId: z.uuid().optional(),
    sandboxSize: z
      .string()
      .trim()
      .min(1)
      .max(32)
      .regex(CLOUD_MACHINE_SIZE_ID)
      .nullable()
      .optional(),
    compactionMode: z.enum(COMPACTION_MODES).nullable().optional(),
    compactionAfterTokens: z
      .number()
      .int()
      .min(COMPACT_TOKENS.min)
      .max(COMPACT_TOKENS.max)
      .nullable()
      .optional(),
  })
  .refine(
    (body) =>
      body.runtimeId !== undefined ||
      body.sandboxSize !== undefined ||
      body.compactionMode !== undefined ||
      body.compactionAfterTokens !== undefined,
    {
      message: "Provide at least one project setting to update",
    },
  )
  .refine((body) => body.compactionMode !== "custom" || body.compactionAfterTokens !== null, {
    message: "Set a token threshold for custom compaction",
  });

export type AddFolderBody = z.infer<typeof addFolderBody>;

export type AddRepositoryBody = z.infer<typeof addRepositoryBody>;
export type UpdateProjectBody = z.infer<typeof updateProjectBody>;
