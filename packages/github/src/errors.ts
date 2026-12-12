import { ConflictError, UnavailableError } from "@aven/server-kit/errors";
import type { GithubApiErrorDetails, GithubRepositoryCreationFailure } from "./types";

export class GithubNotConfiguredError extends UnavailableError {
  constructor() {
    super("GitHub is not configured on this control plane");
  }
}

export class GithubWriteNotGrantedError extends ConflictError {
  constructor(accountLogin: string) {
    super(
      `The Aven app has not been approved to write to ${accountLogin} on GitHub. Approve its new permissions there, then try again.`,
    );
  }
}

export class GithubIssuesNotGrantedError extends ConflictError {
  constructor(accountLogin: string) {
    super(
      `The Aven app has not been approved to read issues on ${accountLogin} on GitHub. Approve its new permissions there to list them here.`,
    );
  }
}

export class GithubNoPushAccessError extends ConflictError {
  constructor(fullName: string) {
    super(`You do not have write access to ${fullName} on GitHub`);
  }
}

export class GithubCreateNotGrantedError extends ConflictError {
  constructor(accountLogin: string) {
    super(
      `Aven needs Administration: read and write permission on ${accountLogin}. The app owner must enable it in GitHub App settings, then the account owner must approve it for this installation.`,
    );
  }
}

export class GithubRepositoryNotCreatedError extends ConflictError {
  constructor(
    fullName: string,
    readonly reason: GithubRepositoryCreationFailure = "unknown",
  ) {
    const messages: Record<GithubRepositoryCreationFailure, string> = {
      "already-exists": `${fullName} already exists on GitHub. Choose Existing to add it, or use a different name.`,
      "invalid-name": `GitHub rejected the repository name for ${fullName}. Use a different name with letters, numbers, dots, hyphens or underscores.`,
      authentication: `GitHub rejected the connection used to create ${fullName}. Reconnect GitHub, then try again.`,
      permission: `GitHub denied access to create ${fullName}. Check the Aven app's permissions and the account's repository-creation policy.`,
      validation: `GitHub rejected the repository settings for ${fullName}. Check the name and visibility, or try creating it on GitHub for more details.`,
      unknown: `GitHub could not create ${fullName}. Try again, or contact your Aven administrator if it keeps failing.`,
    };
    super(messages[reason]);
  }
}

export class GithubUserRequiredError extends ConflictError {
  constructor() {
    super("Connect GitHub to create a repository in your own account, then try again");
  }
}

export class GithubApiError extends UnavailableError {
  constructor(
    message: string,
    readonly status: number,
    readonly details: GithubApiErrorDetails = { validationErrors: [], rateLimited: false },
  ) {
    super(message);
  }
}

export function nullWhenNotFound(error: unknown): null {
  if (error instanceof GithubApiError && error.status === 404) return null;

  throw error;
}

export function fallbackOnStatuses<T>(statuses: readonly number[], fallback: T) {
  return (error: unknown): T => {
    if (error instanceof GithubApiError && statuses.includes(error.status)) return fallback;

    throw error;
  };
}
