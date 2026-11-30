import { Elysia } from "elysia";

import {
  automations,
  botApi,
  botChats,
  botDefaultRuntime,
  botRuntimeId,
  lensProxy,
  previews,
  runsService,
  runtimeHub,
  actionsService,
  shipService,
  threadMessages,
  followUps,
  putAwayThread,
  threadContinuation,
  webhooks,
} from "./composition";
import { errorsRouter } from "@aven/server-kit/errors-router";
import { followUpsRouter } from "./modules/follow-ups/router";
import { foreignOrigin } from "@aven/server-kit/origin-guard";
import { trustedOrigins } from "./modules/auth/service";
import { artifactsRouter } from "./modules/artifacts/router";
import { authRouter } from "./modules/auth/router";
import { automationsRouter } from "./modules/automations/router";
import { botComputerRouter } from "./modules/bots/computer-router";
import { botsRouter } from "./modules/bots/router";
import { webhooksRouter } from "./modules/webhooks/router";
import { cockpitRouter } from "./modules/cockpit/router";
import { computerRouter } from "./modules/computer/router";
import { diffRouter } from "./modules/diff/router";
import { gitCenterRouter } from "./modules/git-center/router";
import { actionsRouter } from "./modules/actions/router";
import { shipRouter } from "./modules/ship/router";
import { filesRouter } from "./modules/files/router";
import { processesRouter } from "./modules/processes/router";
import { useStoredGithubApp } from "./modules/github/app-store";
import { github } from "@aven/github/client";
import { githubRouter } from "./modules/github/router";
import { announcementsRouter } from "./modules/announcements/router";
import { platformRouter } from "./modules/platform/router";
import { serverModelsRouter } from "./modules/server-models/router";
import { cloudLifecycleRouter } from "./modules/cloud-lifecycle/router";
import { cloudSettingsRouter } from "./modules/cloud-settings/router";
import { cloudSizesRouter } from "./modules/cloud-sizes/router";
import { lensRouter } from "./modules/lens/router";
import { preferencesRouter } from "./modules/preferences/router";
import { previewRouter } from "./modules/preview/router";
import { avatarsRouter } from "./modules/avatars/router";
import { profileRouter } from "./modules/profile/router";
import { projectsRouter } from "./modules/projects/router";
import { decisionModelRouter } from "./modules/decision-model/router";
import { providersRouter } from "./modules/providers/router";
import { runnerFolders } from "./modules/runtimes/folders";
import { createLatestRelease } from "./modules/runtimes/latest-release";
import { runtimesRouter } from "./modules/runtimes/router";
import { schedulesRouter } from "./modules/schedules/router";
import { mcpRouter } from "./modules/mcp/router";
import { mcpEndpoint } from "./modules/mcp-access/endpoint";
import { mcpAccessRouter } from "./modules/mcp-access/router";
import { memoryRouter } from "./modules/memory/router";
import { mobilePairRouter } from "./modules/mobile-pair/router";
import { skillsRouter } from "./modules/skills/router";
import { terminalRouter } from "./modules/terminal/router";
import { threadsRouter } from "./modules/threads/router";
import { projectVariablesRouter } from "./modules/variables/project-router";
import { variablesRouter } from "./modules/variables/router";
import { workloadIdentityRouter } from "./modules/workload-identity/router";

await useStoredGithubApp(github);

const latestRelease = createLatestRelease();

export const app = new Elysia({ serve: { idleTimeout: 120 } })
  .onRequest(({ request }) => foreignOrigin(request, trustedOrigins))
  .use(errorsRouter)
  .get("/health", () => ({ status: "ok" }))
  .use(artifactsRouter(runtimeHub))
  .use(authRouter)
  .use(automationsRouter(automations))
  .use(botsRouter(botChats))
  .use(webhooksRouter(webhooks))
  .use(botComputerRouter(runtimeHub, botRuntimeId, botDefaultRuntime))
  .use(cockpitRouter)
  .use(computerRouter(runtimeHub))
  .use(diffRouter(runtimeHub))
  .use(gitCenterRouter(runtimeHub, runsService, threadMessages))
  .use(shipRouter(shipService))
  .use(actionsRouter(actionsService))
  .use(filesRouter(runtimeHub))
  .use(processesRouter(runtimeHub))
  .use(githubRouter())
  .use(platformRouter(putAwayThread, latestRelease))
  .use(announcementsRouter)
  .use(serverModelsRouter)
  .use(cloudSettingsRouter)
  .use(cloudSizesRouter)
  .use(cloudLifecycleRouter)
  .use(lensRouter)
  .use(preferencesRouter)
  .use(profileRouter)
  .use(avatarsRouter)
  .use(projectsRouter(putAwayThread, runnerFolders(runtimeHub)))
  .use(providersRouter)
  .use(decisionModelRouter)
  .use(runtimesRouter(runtimeHub, latestRelease, lensProxy))
  .use(previewRouter(previews))
  .use(schedulesRouter)
  .use(skillsRouter)
  .use(mcpRouter)
  .use(mcpAccessRouter)
  .use(mcpEndpoint(botApi, process.env.AVEN_VERSION ?? "dev"))
  .use(memoryRouter)
  .use(mobilePairRouter)
  .use(terminalRouter(runtimeHub))
  .use(followUpsRouter(followUps))
  .use(threadsRouter(runsService, threadMessages, putAwayThread, threadContinuation))
  .use(variablesRouter)
  .use(projectVariablesRouter)
  .use(workloadIdentityRouter);

export type App = typeof app;
