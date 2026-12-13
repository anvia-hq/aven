import { useCallback } from "react";

import { useLocalStorage } from "@aven/ui/use-local-storage";
import { usePanel } from "@/hooks/use-panel";
import { forgetStoredKeysStartingWith, registerUserState } from "@/lib/user-state";

const THREAD_PREFIX = "aven.thread.";
const LAYOUT_PREFIX = `react-resizable-panels:${THREAD_PREFIX}`;
const OVERVIEW_DEFAULT_KEY = "aven.overview.default-open";

registerUserState(() => {
  forgetStoredKeysStartingWith(THREAD_PREFIX);
  forgetStoredKeysStartingWith(LAYOUT_PREFIX);
});

export function useThreadPanels(threadId: string) {
  const key = (name: string) => `${THREAD_PREFIX}${threadId}.${name}-open`;
  const [storedDefault, setDefaultOverview] = useLocalStorage(OVERVIEW_DEFAULT_KEY, true);
  const defaultOverview = typeof storedDefault === "boolean" ? storedDefault : true;
  const {
    open: overviewOpen,
    toggle: toggleRawOverview,
    show: showRawOverview,
    close: closeRawOverview,
  } = usePanel(key("overview"), defaultOverview);
  const toggleOverview = useCallback(() => {
    setDefaultOverview(!overviewOpen);
    toggleRawOverview();
  }, [overviewOpen, toggleRawOverview, setDefaultOverview]);
  const showOverview = useCallback(() => {
    setDefaultOverview(true);
    showRawOverview();
  }, [showRawOverview, setDefaultOverview]);
  const closeOverview = useCallback(() => {
    setDefaultOverview(false);
    closeRawOverview();
  }, [closeRawOverview, setDefaultOverview]);
  const overview = {
    open: overviewOpen,
    toggle: toggleOverview,
    show: showOverview,
    close: closeOverview,
  };
  const diff = usePanel(key("diff"), false);
  const files = usePanel(key("files"), false);
  const terminal = usePanel(key("terminal"), false);
  const preview = usePanel(key("preview"), false);
  return { overview, diff, files, terminal, preview };
}
