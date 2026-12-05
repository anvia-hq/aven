import { db } from "@aven/db/client";
import { accounts } from "@aven/db/schema/accounts";
import { invitations } from "@aven/db/schema/invitations";
import { members } from "@aven/db/schema/members";
import { organizations } from "@aven/db/schema/organizations";
import { sessions } from "@aven/db/schema/sessions";
import { users } from "@aven/db/schema/users";
import { verifications } from "@aven/db/schema/verifications";
import { betterAuth } from "better-auth";
import { drizzleAdapter } from "better-auth/adapters/drizzle";
import { APIError } from "better-auth/api";
import { bearer, organization } from "better-auth/plugins";
import { and, eq } from "drizzle-orm";

import { platformService } from "../platform/service";
import { emailLoginOf } from "./email-login";
import { parseOrigins } from "./origins";
import { socialProvidersOf } from "./social";

const secret = process.env.BETTER_AUTH_SECRET;

if (!secret) throw new Error("BETTER_AUTH_SECRET is not set");

export const personalOrganizationId = (userId: string) => `personal-${userId}`;

export async function ensurePersonalOrganization(userId: string) {
  const [user] = await db.select({ name: users.name }).from(users).where(eq(users.id, userId));

  if (!user) throw new Error(`Cannot create an organization: user ${userId} does not exist`);

  const organizationId = personalOrganizationId(userId);
  await db.transaction(async (tx) => {
    await tx
      .insert(organizations)
      .values({ id: organizationId, name: `${user.name}'s organization`, slug: organizationId })
      .onConflictDoNothing();
    await tx
      .insert(members)
      .values({ id: crypto.randomUUID(), organizationId, userId, role: "owner" })
      .onConflictDoNothing();
  });
  return organizationId;
}

const baseURL = process.env.BETTER_AUTH_URL ?? "http://localhost:5173";
const socialProviders = socialProvidersOf(process.env, baseURL);

export const githubLoginEnabled = "github" in socialProviders;
export const emailLoginEnabled = emailLoginOf(process.env, githubLoginEnabled);

export const trustedOrigins = parseOrigins(process.env.TRUSTED_ORIGINS ?? "http://localhost:5173");

export const auth = betterAuth({
  secret,
  baseURL,
  basePath: "/auth",
  trustedOrigins,
  database: drizzleAdapter(db, {
    provider: "pg",
    schema: {
      user: users,
      session: sessions,
      account: accounts,
      verification: verifications,
      organization: organizations,
      member: members,
      invitation: invitations,
    },
  }),
  emailAndPassword: { enabled: emailLoginEnabled },
  socialProviders,
  plugins: [organization(), bearer()],
  databaseHooks: {
    user: {
      create: {
        before: async (user) => {
          if (!(await platformService.canRegister(user.email))) {
            throw new APIError("FORBIDDEN", { message: "Registration is closed" });
          }
        },
      },
    },
    session: {
      create: {
        before: async (session) => ({
          data: {
            ...session,
            activeOrganizationId: await ensurePersonalOrganization(session.userId),
          },
        }),
      },
    },
  },
});

export const authService = {
  getSession: (headers: Headers) => auth.api.getSession({ headers }),
  isMember: async (userId: string, organizationId: string) => {
    const [member] = await db
      .select({ id: members.id })
      .from(members)
      .where(and(eq(members.userId, userId), eq(members.organizationId, organizationId)))
      .limit(1);
    return member !== undefined;
  },
};
