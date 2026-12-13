import { MAX_SKILL_NAME, SKILL_NAME } from "@aven/agents/skills";
import { DRIVING_DAYS_MAX } from "@aven/protocol/drivers";
import { ATTACHMENT_LIMITS, MENTION_LIMIT, mentionToken } from "@aven/protocol/events";
import { THREAD_TITLE_MAX } from "@aven/protocol/threads";
import { z } from "zod";

import { attachmentBody } from "@aven/server-kit/attachments";

export const threadParams = z.object({ id: z.uuid() });

const threadColor = z
  .string()
  .regex(/^#[0-9a-f]{6}$/)
  .nullable();

export const messagesBeforeQuery = z.object({ before: z.coerce.number().int().min(0) });

export const exportQuery = z.object({ format: z.string().optional() });

export const createThreadBody = z.object({
  projectId: z.uuid(),
  runtimeId: z.uuid().optional(),
  title: z.string().trim().min(1).max(THREAD_TITLE_MAX).optional(),
  providerId: z.uuid().optional(),
});

export const updateThreadBody = z
  .object({
    title: z.string().trim().min(1).max(THREAD_TITLE_MAX).optional(),
    state: z.enum(["open", "snoozed", "archived"]).optional(),
    visibility: z.enum(["private", "workspace"]).optional(),
    driving: z.number().int().min(1).max(DRIVING_DAYS_MAX).nullable().optional(),
    markColor: threadColor.optional(),
  })
  .refine(
    (body) =>
      body.title !== undefined ||
      body.state !== undefined ||
      body.visibility !== undefined ||
      body.driving !== undefined ||
      body.markColor !== undefined,
    {
      message: "Nothing to update",
    },
  );

const modelSelection = {
  providerId: z.uuid().optional(),
  modelId: z.string().trim().min(1).max(200).optional(),
  reasoningEffort: z.string().trim().min(1).max(20).optional(),
};

export const shipBody = z
  .object({ ...modelSelection, mode: z.enum(["update", "new"]).optional() })
  .optional();

export const compactBody = z.object(modelSelection).optional();

export const declineQuestionBody = z.object(modelSelection).optional();

const workspacePath = z
  .string()
  .min(1)
  .max(1024)
  .refine(
    (path) =>
      !path.includes("\0") &&
      (path.endsWith("/") ? path.slice(0, -1) : path)
        .split("/")
        .every((part) => part && part !== ".."),
    {
      message: "Not a path inside the workspace",
    },
  );

const mention = z.discriminatedUnion("type", [
  z.object({ type: z.literal("file"), name: workspacePath, ...mentionRange() }),
  z.object({
    type: z.literal("skill"),
    name: z.string().max(MAX_SKILL_NAME).regex(SKILL_NAME),
    ...mentionRange(),
  }),
]);

function mentionRange() {
  return { from: z.int().min(0), to: z.int().min(0) };
}

export const sendMessageBody = z
  .object({
    prompt: z.string().trim().max(20_000),
    steerId: z
      .string()
      .min(8)
      .max(64)
      .regex(/^[\w-]+$/)
      .optional(),
    attachments: z.array(attachmentBody).max(ATTACHMENT_LIMITS.count).optional(),
    mentions: z.array(mention).max(MENTION_LIMIT).optional(),
    ...modelSelection,
  })
  .refine((body) => body.prompt.length > 0 || (body.attachments?.length ?? 0) > 0, {
    message: "Write a message or attach a file",
  })
  .refine(
    ({ prompt, mentions = [] }) =>
      mentions.every((found) => prompt.slice(found.from, found.to) === mentionToken(found)),
    { message: "A mention is not where the prompt has it", path: ["mentions"] },
  );

export const answerQuestionBody = z.object({
  answers: z
    .array(
      z.object({
        questionId: z.string().min(1).max(100),
        value: z.string().trim().min(1).max(20_000),
      }),
    )
    .min(1)
    .max(4),
  secretScope: z.enum(["project", "personal"]).default("project"),
  skipSecrets: z.boolean().optional(),
  ...modelSelection,
});

export const respondUiBody = z.object({
  values: z
    .record(z.string().min(1).max(128), z.unknown())
    .refine((value) => Object.keys(value).length <= 100, {
      message: "Form submission cannot have more than 100 fields",
    })
    .refine(
      (value) => {
        try {
          return JSON.stringify(value).length <= 64_000;
        } catch {
          return false;
        }
      },
      { message: "Form submission exceeds the 64 KB limit" },
    ),
  ...modelSelection,
});

export type CreateThreadBody = z.infer<typeof createThreadBody>;
export type UpdateThreadBody = z.infer<typeof updateThreadBody>;
export const continueBody = z.object({ runtimeId: z.uuid(), ...modelSelection });

export type SendMessageBody = z.infer<typeof sendMessageBody>;
export type AnswerQuestionBody = z.infer<typeof answerQuestionBody>;
export type RespondUiBody = z.infer<typeof respondUiBody>;
export type CompactBody = z.infer<typeof compactBody>;
export type DeclineQuestionBody = z.infer<typeof declineQuestionBody>;
