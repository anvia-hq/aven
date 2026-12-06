import { cn } from "cn";
import {
  useCallback,
  useEffect,
  useRef,
  useState,
  type CSSProperties,
  type ReactNode,
} from "react";

const FADE_PX = 20;

export function HorizontalScrollStrip({
  className,
  children,
}: {
  className?: string;
  children: ReactNode;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const [edges, setEdges] = useState({ left: false, right: false });

  const measure = useCallback(() => {
    const el = ref.current;

    if (!el) return;

    const left = el.scrollLeft > 1;
    const right = el.scrollLeft + el.clientWidth < el.scrollWidth - 1;
    setEdges((current) =>
      current.left === left && current.right === right ? current : { left, right },
    );
  }, []);

  useEffect(() => {
    const el = ref.current;

    if (!el) return;

    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);

    if (el.firstElementChild) observer.observe(el.firstElementChild);

    return () => observer.disconnect();
  }, [measure, children]);

  const maskImage =
    edges.left || edges.right
      ? `linear-gradient(to right, ${edges.left ? `transparent 0, black ${FADE_PX}px` : "black 0"}, ${edges.right ? `black calc(100% - ${FADE_PX}px), transparent 100%` : "black 100%"})`
      : undefined;

  return (
    <div
      ref={ref}
      onScroll={measure}
      style={maskImage ? ({ maskImage, WebkitMaskImage: maskImage } as CSSProperties) : undefined}
      className={cn(
        "flex min-w-0 flex-1 items-center gap-2 overflow-x-auto py-1 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden",
        className,
      )}
    >
      {children}
    </div>
  );
}
