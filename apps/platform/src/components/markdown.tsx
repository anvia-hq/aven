import { StreamMarkdown } from "@anvia/react/stream";
import { useMemo } from "react";
import type { ComponentProps } from "react";
import type { Components } from "react-markdown";

import { CodeBlock } from "@/modules/files/components/code-block";

import { GithubMark } from "./brand-icons";
import { MarkdownTable } from "@aven/ui/markdown-table";

const PULL_REQUEST_URL = /^https:\/\/github\.com\/[^/]+\/[^/]+\/pull\/\d+/;

export function ExternalLink({
  node: _node,
  children,
  ...props
}: ComponentProps<"a"> & { node?: unknown }) {
  return (
    <a {...props} target="_blank" rel="noreferrer noopener">
      {props.href && PULL_REQUEST_URL.test(props.href) && (
        <GithubMark className="mr-1 inline size-[1em] align-[-0.125em]" />
      )}
      {children}
    </a>
  );
}

export const MARKDOWN_CLASS =
  "prose max-w-none min-w-0 text-sm leading-6 break-words prose-headings:font-semibold prose-headings:[&_code]:text-(--tw-prose-code) prose-h1:text-xl prose-h2:text-lg prose-h3:text-base prose-h4:text-sm prose-headings:leading-snug prose-pre:overflow-x-auto prose-pre:rounded-md prose-pre:text-[1em] prose-pre:leading-6 prose-code:rounded prose-code:bg-code/7 prose-code:px-1 prose-code:py-0.5 prose-code:text-[0.85em] prose-code:font-medium prose-code:before:content-none prose-code:after:content-none prose-pre:[&_code]:bg-transparent prose-pre:[&_code]:p-0 prose-table:my-0 prose-table:text-[1em] prose-table:leading-6 prose-thead:bg-foreground/5 prose-th:px-4 prose-th:py-2.5 prose-th:text-[0.85em] prose-th:font-medium prose-th:text-muted-foreground prose-td:px-4 prose-td:py-3 [--tw-prose-th-borders:color-mix(in_oklch,var(--foreground),transparent_88%)] [--tw-prose-td-borders:color-mix(in_oklch,var(--foreground),transparent_92%)] [&_tbody_tr:last-child]:border-b-0 prose-a:underline prose-p:my-2.5 prose-ul:my-2.5 prose-ul:ps-[1.125em] prose-ol:my-2.5 prose-li:my-0.5 prose-headings:mt-5 prose-headings:mb-2 prose-pre:my-3 prose-blockquote:my-2.5 prose-blockquote:font-normal prose-blockquote:not-italic prose-blockquote:text-muted-foreground prose-blockquote:before:content-none prose-blockquote:after:content-none prose-hr:my-4! prose-hr:border-dashed *:first:mt-0 *:last:mb-0";

export const settled = { a: ExternalLink, pre: CodeBlock, table: MarkdownTable };
const streaming = {
  a: ExternalLink,
  table: MarkdownTable,
  pre: (props: ComponentProps<typeof CodeBlock>) => <CodeBlock {...props} live />,
};

export function Markdown({
  children,
  live = false,
  components: extra,
}: {
  children: string;
  live?: boolean;
  components?: Components;
}) {
  const base = live ? streaming : settled;
  const merged = useMemo(() => (extra ? { ...base, ...extra } : base), [base, extra]);
  return (
    <StreamMarkdown content={children} live={live} components={merged} className={MARKDOWN_CLASS} />
  );
}
