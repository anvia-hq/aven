import type { AnyTool } from "@anvia/core";
import { ToolOutput } from "@anvia/core/tool";
import { isRichToolOutput } from "@aven/agents/strict-tool-output";
import { asRecord } from "@aven/agents/values";
import { codexAuthSecrets, parseCodexAuth } from "@aven/protocol/codex-auth";
import { MIN_REDACTED_LENGTH } from "@aven/protocol/variables";
import type { RunEnvVar, RunSecrets } from "@aven/protocol/types";

import { wrapTools } from "../tools/wrap-tools";

export { MIN_REDACTED_LENGTH };
export const REDACTED = "[redacted]";

const BENIGN_MCP_HEADERS = new Set([
  "accept",
  "content-type",
  "user-agent",
  "accept-encoding",
  "accept-language",
]);

export function collectRunSecretVariables(secrets: RunSecrets | undefined): RunEnvVar[] {
  const variables: RunEnvVar[] = [];

  if (secrets?.env) variables.push(...secrets.env);

  if (secrets?.github?.token) {
    variables.push({ name: "GH_TOKEN", value: secrets.github.token, secret: true });
  }

  if (secrets?.gatewayToken) {
    variables.push({ name: "AVEN_GATEWAY_TOKEN", value: secrets.gatewayToken, secret: true });
  }

  if (secrets?.claudeToken) {
    variables.push({ name: "CLAUDE_CODE_OAUTH_TOKEN", value: secrets.claudeToken, secret: true });
  }

  if (secrets?.codexToken) {
    const auth = parseCodexAuth(secrets.codexToken);

    if (auth) {
      codexAuthSecrets(auth).forEach((value, index) =>
        variables.push({ name: `CODEX_AUTH_${index}`, value, secret: true }),
      );
    } else {
      variables.push({ name: "CODEX_API_KEY", value: secrets.codexToken, secret: true });
    }
  }

  if (secrets?.webSearch?.apiKey) {
    variables.push({ name: "TAVILY_API_KEY", value: secrets.webSearch.apiKey, secret: true });
  }

  if (secrets?.identity?.credential) {
    variables.push({
      name: "AVEN_IDENTITY_CREDENTIAL",
      value: secrets.identity.credential,
      secret: true,
    });
  }

  if (secrets?.lens?.secretKey) {
    variables.push({ name: "AVEN_LENS_SECRET_KEY", value: secrets.lens.secretKey, secret: true });
  }

  if (secrets?.mcp) {
    for (const server of secrets.mcp) {
      if (!server.headers) continue;

      for (const [headerName, headerValue] of Object.entries(server.headers)) {
        if (BENIGN_MCP_HEADERS.has(headerName.toLowerCase())) continue;

        variables.push({
          name: `MCP_${server.name}_${headerName}`,
          value: headerValue,
          secret: true,
        });
        const authMatch = headerValue.match(/^(?:Bearer|Basic|Token)\s+(.+)$/i);

        if (authMatch?.[1]) {
          variables.push({
            name: `MCP_${server.name}_${headerName}_TOKEN`,
            value: authMatch[1],
            secret: true,
          });
        }
      }
    }
  }

  return variables;
}

export function runSecretsRedactor(secrets: RunSecrets | undefined) {
  return secretRedactor(collectRunSecretVariables(secrets));
}

export function secretRedactor(variables: readonly RunEnvVar[] | undefined) {
  const secrets = [
    ...new Set(
      (variables ?? []).flatMap(({ secret, value }) =>
        secret && value.length >= MIN_REDACTED_LENGTH ? [value] : [],
      ),
    ),
  ].sort((a, b) => b.length - a.length);

  if (secrets.length === 0) return undefined;

  const hide = (text: string) =>
    secrets.reduce((hidden, secret) => hidden.replaceAll(secret, REDACTED), text);
  const redactObject = (
    record: Record<string, unknown>,
    skipKey?: string,
  ): Record<string, unknown> =>
    Object.fromEntries(
      Object.entries(record).map(([key, entry]) => [key, key === skipKey ? entry : walk(entry)]),
    );
  const redactRichPart = (part: unknown): unknown => {
    const entry = asRecord(part);

    if (entry.type === "file") {
      const data = asRecord(entry.data);

      if (data.type === "data" && typeof data.data === "string") {
        return Object.fromEntries(
          Object.entries(entry).map(([key, field]) => [
            key,
            key === "data" ? redactObject(data, "data") : walk(field),
          ]),
        );
      }
    }

    return walk(part);
  };
  const walk = (value: unknown): unknown => {
    if (typeof value === "string") return hide(value);

    if (Array.isArray(value)) return value.map(walk);

    if (isRichToolOutput(value)) {
      const content = asRecord(value).content;

      if (Array.isArray(content)) {
        return ToolOutput.content(
          content.map(redactRichPart) as Parameters<typeof ToolOutput.content>[0],
        );
      }
    }

    const plain =
      typeof value === "object" &&
      value !== null &&
      [Object.prototype, null].includes(Object.getPrototypeOf(value));

    if (!plain) return value;

    return redactObject(value as Record<string, unknown>);
  };
  return <T>(result: T): T => walk(result) as T;
}

function redactThrown(
  error: unknown,
  redact: <T>(result: T) => T,
  seen: WeakSet<object> = new WeakSet(),
): unknown {
  if (!(error instanceof Error)) return redact(error);

  if (seen.has(error)) return error;

  seen.add(error);
  const cleaned = redact(error.message);
  const hasCause = "cause" in error && error.cause !== undefined;
  const cleanedCause = hasCause ? redactThrown(error.cause, redact, seen) : undefined;

  if (cleaned === error.message && (!hasCause || cleanedCause === error.cause)) return error;

  const next = hasCause ? new Error(cleaned, { cause: cleanedCause }) : new Error(cleaned);
  next.name = error.name;
  return next;
}

export function redactingTools(tools: readonly AnyTool[], redact: <T>(result: T) => T): AnyTool[] {
  return wrapTools(tools, async (tool, args, context) => {
    try {
      return redact(await tool.call(args, context));
    } catch (error) {
      throw redactThrown(error, redact);
    }
  });
}
