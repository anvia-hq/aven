import type { JsonValue } from "@anvia/core";
import { backendSupports } from "@aven/protocol/runtime-wire";
import { PANEL_EXIT_MS } from "@aven/ui/panel-enter";
import {
  ResizableHandle,
  ResizablePanel,
  ResizablePanelGroup,
  useDefaultLayout,
} from "@aven/ui/resizable";
import { useHeldValue } from "@aven/ui/use-held";
import { safeStorage } from "@aven/ui/use-local-storage";
import { useMediaQuery } from "@aven/ui/use-media-query";
import { cn } from "cn";
import { useCallback, useMemo } from "react";

import { NotFound } from "@/components/not-found";
import {
  GenerativeUiHostContext,
  toolOutputsFromMessages,
} from "@/modules/generative-ui/hooks/use-generative-ui-host";
import { useThreadDiff } from "@/modules/diff/hooks/use-thread-diff";
import { useOpenInExplorer } from "@/modules/files/hooks/use-open-in-explorer";
import { OverviewColumn } from "@/modules/overview/components/overview-column";
import { useOfferPreview, usePreviewOffer } from "@/modules/preview/hooks/use-preview-offer";
import { ProjectInfo } from "@/modules/projects/components/project-info";

import { activePlanOf } from "../active-plan";
import { useCompactThread } from "../hooks/use-compact-thread";
import { useElementHeight } from "../hooks/use-element-height";
import { useFirstPrompt } from "../hooks/use-first-prompt";
import { useFollowUps } from "../hooks/use-follow-ups";
import { useModelSelection } from "../hooks/use-model-selection";
import { OpenFileContext } from "../hooks/use-open-file";
import { usePullRequestChecks } from "../hooks/use-pull-request-checks";
import { useThread } from "../hooks/use-thread";
import { useThreadPanels } from "../hooks/use-thread-panels";
import { AnswerForm } from "./answer-form";
import { FollowUpChips } from "./follow-up-chips";
import { HorizontalScrollStrip } from "./horizontal-scroll-strip";
import { PlanCard } from "./plan-card";
import { PromptInput } from "./prompt-input";
import { SharedNotice } from "./shared-notice";
import { ShipBar } from "./ship-bar";
import { ThreadHeader } from "./thread-header";
import { ThreadMessages } from "./thread-messages";
import { ThreadSidePanels } from "./thread-side-panels";

type Props = { threadId: string; split?: boolean; onClose?: () => void };

export function ThreadPane({ threadId, split, onClose }: Props) {
  const {
    thread,
    owned,
    viewer,
    driven,
    loaded,
    messages,
    handoffs,
    narrations,
    sandboxPhase,
    earlier,
    hidden,
    loadingEarlier,
    loadEarlier,
    pending,
    steers,
    running,
    startedAt,
    usage,
    synced,
    error,
    question,
    interactiveForm,
    send,
    showShip,
    answer,
    respondUi,
    cancel,
    decline,
  } = useThread(threadId);
  useFirstPrompt(threadId, send);
  const followUps = useFollowUps(threadId, loaded && synced, running, messages, viewer);
  const { selection } = useModelSelection(threadId, thread?.agentBackend);
  const { compacting, compact } = useCompactThread(threadId, thread?.agentBackend);
  const supportsCompaction = backendSupports(thread?.agentBackend, "compaction");
  const canCompact = owned && !running && !question && supportsCompaction;
  const wide = useMediaQuery("(min-width: 1024px)");
  const panels = useThreadPanels(threadId);
  const { overview, diff, files, terminal, preview } = panels;
  const openInExplorer = useOpenInExplorer(threadId);
  const showFiles = files.show;
  const openFile = useCallback(
    (path: string) => {
      openInExplorer(path);
      showFiles();
    },
    [openInExplorer, showFiles],
  );
  const previewOffer = usePreviewOffer(threadId, preview.show);
  const offerPreview = useOfferPreview();
  const sideWanted =
    !split && (diff.open || files.open || (owned && (terminal.open || preview.open)));
  const sideOpen = useHeldValue(sideWanted || null, PANEL_EXIT_MS).shown !== null;
  const panelIds = sideOpen ? ["conversation", "side"] : ["conversation"];
  const unshipped = useThreadDiff(threadId, "unshipped", running, true, { summaryOnly: true });
  const prChecks = usePullRequestChecks(threadId, thread?.pullRequests ?? [], running);
  const activePlan = useMemo(
    () => activePlanOf(messages, running, pending.length > 0),
    [messages, running, pending.length],
  );
  const toolOutputs = useMemo(() => toolOutputsFromMessages(messages), [messages]);
  const showDiff = diff.show;
  const openPort = useCallback(
    (port: number, path?: string) => offerPreview(threadId, port, path),
    [offerPreview, threadId],
  );
  const uiHost = useMemo(
    () => ({
      canInteract: owned || driven,
      activeFormToolCallId: interactiveForm?.id,
      toolOutputs,
      onSendMessage: (prompt: string) => send({ prompt, attachments: [], mentions: [] }, selection),
      onRespondForm: (values: Record<string, JsonValue>) => respondUi(values, selection),
      onDeclineForm: () => decline(selection),
      onOpenFile: split ? undefined : openFile,
      onOpenChanges: split ? undefined : showDiff,
      onOpenPort: owned && !split ? openPort : undefined,
    }),
    [
      decline,
      driven,
      interactiveForm?.id,
      openFile,
      openPort,
      owned,
      respondUi,
      selection,
      send,
      showDiff,
      split,
      toolOutputs,
    ],
  );
  const layout = useDefaultLayout({
    id: `aven.thread.${threadId}.panels.${wide ? "row" : "column"}`,
    panelIds,
    storage: safeStorage,
  });

  const { source: composer, target: conversation } = useElementHeight<
    HTMLDivElement,
    HTMLDivElement
  >("--composer-height", loaded && thread !== undefined);

  if (!loaded) return null;

  if (!thread) {
    return <NotFound title="Thread not found" to="/threads" back="Back to threads" />;
  }

  const runSelection = selection;

  const chips = (
    <FollowUpChips
      suggestions={followUps.suggestions}
      onPick={(prompt) => {
        followUps.clear();
        void send({ prompt, attachments: [], mentions: [] }, runSelection);
      }}
    />
  );

  return (
    <div className="flex h-(--app-height) min-w-0 flex-col">
      <div className="min-h-0 flex-1">
        <ResizablePanelGroup
          orientation={wide ? "horizontal" : "vertical"}
          defaultLayout={layout.defaultLayout}
          onLayoutChanged={layout.onLayoutChanged}
        >
          <ResizablePanel id="conversation" defaultSize="50" minSize="30">
            <div
              className={cn(
                "relative @container flex h-full min-w-0 flex-col overflow-clip bg-background",
              )}
            >
              <ThreadHeader
                thread={thread}
                panels={panels}
                owned={owned}
                driven={driven}
                onClose={onClose}
              />
              <div ref={conversation} className="relative min-h-0 flex-1">
                <OpenFileContext value={split ? undefined : openFile}>
                  <GenerativeUiHostContext value={uiHost}>
                    <ThreadMessages
                      threadId={thread.id}
                      runtimeId={thread.runtimeId}
                      projectId={thread.projectId}
                      markColor={thread.markColor}
                      messages={messages}
                      handoffs={handoffs}
                      narrations={narrations}
                      sandboxPhase={sandboxPhase}
                      prChecks={prChecks}
                      onOpenChanges={split ? undefined : diff.show}
                      earlier={earlier}
                      hidden={hidden}
                      loadingEarlier={loadingEarlier}
                      onLoadEarlier={() => void loadEarlier()}
                      pending={pending}
                      steers={steers}
                      running={running}
                      viewer={viewer}
                      startedAt={startedAt}
                      error={error}
                      aside={
                        overview.open &&
                        !split && (
                          <OverviewColumn
                            thread={thread}
                            plan={activePlan ? { tasks: activePlan, live: running } : null}
                            usage={usage}
                            synced={synced}
                            owned={owned}
                            onCompact={
                              supportsCompaction
                                ? {
                                    run: () => void compact(),
                                    busy: compacting,
                                    disabled: !canCompact,
                                  }
                                : undefined
                            }
                          />
                        )
                      }
                    />
                  </GenerativeUiHostContext>
                </OpenFileContext>
                <div
                  ref={composer}
                  className={cn(
                    "pointer-events-none absolute inset-x-0 bottom-0 bg-gradient-to-t from-background from-60% to-transparent pt-8",
                    overview.open && !split && "@4xl:pr-72",
                  )}
                >
                  <div className="pointer-events-auto mx-auto w-full max-w-3xl px-4 pb-6">
                    {activePlan && (
                      <div className={cn("pb-2", overview.open && !split && "@4xl:hidden")}>
                        <PlanCard key={thread.id} tasks={activePlan} live={running} />
                      </div>
                    )}
                    {owned && (
                      <ShipBar
                        thread={thread}
                        unshipped={unshipped}
                        showShip={showShip}
                        send={send}
                        selection={runSelection}
                        panels={panels}
                        split={split}
                        suggestions={question ? null : chips}
                      />
                    )}
                    {!owned && <SharedNotice thread={thread} driven={driven} />}
                    {(owned || driven) &&
                      (question ? (
                        <AnswerForm
                          key={question.id}
                          tool={question}
                          threadId={thread.id}
                          backend={thread.agentBackend}
                          onSubmit={answer}
                          onDecline={decline}
                        />
                      ) : (
                        <>
                          {!owned && (
                            <HorizontalScrollStrip className="pb-2">{chips}</HorizontalScrollStrip>
                          )}
                          <PromptInput
                            threadId={thread.id}
                            running={running}
                            backend={thread.agentBackend}
                            onStop={cancel}
                            onCompact={compact}
                            placeholder="Reply to the agent…"
                            onSubmit={send}
                            tools={<ProjectInfo projectId={thread.projectId} />}
                          />
                        </>
                      ))}
                  </div>
                </div>
              </div>
            </div>
          </ResizablePanel>
          {sideOpen && (
            <>
              <ResizableHandle />
              <ResizablePanel id="side" defaultSize="50" minSize="25">
                <ThreadSidePanels
                  threadId={thread.id}
                  runtimeId={thread.runtimeId}
                  running={running}
                  panels={panels}
                  previewOffer={previewOffer}
                  owned={owned}
                />
              </ResizablePanel>
            </>
          )}
        </ResizablePanelGroup>
      </div>
    </div>
  );
}
