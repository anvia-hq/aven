import { createContext, useContext } from "react";

export const OpenFileContext = createContext<((path: string) => void) | undefined>(undefined);

export function useOpenFile() {
  return useContext(OpenFileContext);
}
