import { useEffect, useRef } from "react";
import { ExternalLink, Image as ImageIcon } from "lucide-react";
import type { WallpaperItem } from "../lib/bridge";

type CardContextMenuProps = {
  item: WallpaperItem;
  x: number;
  y: number;
  disabled: boolean;
  onApply: (id: string) => void;
  onOpen: (url: string) => void;
  onClose: () => void;
};

const MENU_WIDTH = 188;
const MENU_HEIGHT = 84;
const VIEWPORT_MARGIN = 8;

function clampPosition(x: number, y: number) {
  return {
    left: Math.max(VIEWPORT_MARGIN, Math.min(x, window.innerWidth - MENU_WIDTH - VIEWPORT_MARGIN)),
    top: Math.max(VIEWPORT_MARGIN, Math.min(y, window.innerHeight - MENU_HEIGHT - VIEWPORT_MARGIN)),
  };
}

const ITEM_CLASS =
  "flex w-full cursor-pointer items-center gap-2 rounded-lg px-2.5 py-1.5 text-left text-[13px] text-foreground outline-none transition-colors duration-100 hover:bg-accent-soft focus-visible:bg-accent-soft disabled:pointer-events-none disabled:opacity-40";

export function CardContextMenu({
  item,
  x,
  y,
  disabled,
  onApply,
  onOpen,
  onClose,
}: CardContextMenuProps) {
  const ref = useRef<HTMLDivElement>(null);
  const position = clampPosition(x, y);

  useEffect(() => {
    const handlePointerDown = (event: globalThis.MouseEvent) => {
      if (ref.current && event.target instanceof Node && ref.current.contains(event.target)) return;
      onClose();
    };
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") onClose();
    };
    const handleDismiss = () => onClose();

    window.addEventListener("mousedown", handlePointerDown, true);
    window.addEventListener("keydown", handleKeyDown);
    window.addEventListener("blur", handleDismiss);
    window.addEventListener("resize", handleDismiss);
    window.addEventListener("scroll", handleDismiss, true);
    return () => {
      window.removeEventListener("mousedown", handlePointerDown, true);
      window.removeEventListener("keydown", handleKeyDown);
      window.removeEventListener("blur", handleDismiss);
      window.removeEventListener("resize", handleDismiss);
      window.removeEventListener("scroll", handleDismiss, true);
    };
  }, [onClose]);

  return (
    <div
      ref={ref}
      role="menu"
      aria-label="壁纸操作"
      style={{ left: position.left, top: position.top }}
      className="wr-context-menu fixed z-50 min-w-[188px] rounded-xl border border-border bg-popover p-1 text-foreground shadow-[0_12px_32px_-10px_rgba(0,0,0,0.45)]"
    >
      <button
        type="button"
        role="menuitem"
        className={ITEM_CLASS}
        disabled={disabled}
        onClick={() => {
          onApply(item.id);
          onClose();
        }}
      >
        <ImageIcon className="h-3.5 w-3.5 text-muted" />
        设为壁纸
      </button>
      <button
        type="button"
        role="menuitem"
        className={ITEM_CLASS}
        onClick={() => {
          onOpen(item.pageUrl);
          onClose();
        }}
      >
        <ExternalLink className="h-3.5 w-3.5 text-muted" />
        在 Wallhaven 打开
      </button>
    </div>
  );
}
