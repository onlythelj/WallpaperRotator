import { useEffect, useRef, type MouseEvent } from "react";
import { Clock, Copy, KeyRound, Minus, Moon, Square, Sun, X } from "lucide-react";
import { Button } from "./ui/button";
import { cn } from "../lib/utils";
import appIcon from "../assets/app-icon.png";

type HeaderProps = {
  hasKey: boolean;
  auto: boolean;
  countdownText: string;
  theme: "dark" | "light";
  maximized: boolean;
  onToggleTheme: () => void;
  onOpenKey: () => void;
  onDragStart: () => void;
  onMinimize: () => void;
  onToggleMaximize: () => void;
  onClose: () => void;
};

function isInteractiveTarget(target: EventTarget | null): boolean {
  return target instanceof Element && target.closest("button, input, a, [data-no-drag]") !== null;
}

const CAPTION_BUTTON =
  "flex h-8 w-9 cursor-pointer items-center justify-center rounded-lg text-muted outline-none transition-colors duration-150 hover:bg-field hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring/50";

export function Header({
  hasKey,
  auto,
  countdownText,
  theme,
  maximized,
  onToggleTheme,
  onOpenKey,
  onDragStart,
  onMinimize,
  onToggleMaximize,
  onClose,
}: HeaderProps) {
  const dragCleanupRef = useRef<(() => void) | null>(null);

  useEffect(() => {
    return () => {
      if (dragCleanupRef.current) dragCleanupRef.current();
    };
  }, []);

  // Drag starts only after the cursor moves past a small threshold, so a plain
  // click or double-click on the empty header area still reaches the page.
  const handleMouseDown = (event: MouseEvent<HTMLElement>) => {
    if (event.button !== 0 || isInteractiveTarget(event.target)) return;
    if (dragCleanupRef.current) dragCleanupRef.current();
    const startX = event.screenX;
    const startY = event.screenY;
    let started = false;

    function cleanup() {
      window.removeEventListener("mousemove", handleMove);
      window.removeEventListener("mouseup", cleanup);
      dragCleanupRef.current = null;
    }

    function handleMove(moveEvent: globalThis.MouseEvent) {
      if (started) return;
      if (Math.abs(moveEvent.screenX - startX) < 4 && Math.abs(moveEvent.screenY - startY) < 4) {
        return;
      }
      started = true;
      cleanup();
      onDragStart();
    }

    dragCleanupRef.current = cleanup;
    window.addEventListener("mousemove", handleMove);
    window.addEventListener("mouseup", cleanup);
  };

  const handleDoubleClick = (event: MouseEvent<HTMLElement>) => {
    if (isInteractiveTarget(event.target)) return;
    onToggleMaximize();
  };

  return (
    <header
      className="relative z-10 flex h-14 shrink-0 items-center justify-between gap-4 border-b border-border bg-panel pl-5 pr-3"
      onMouseDown={handleMouseDown}
      onDoubleClick={handleDoubleClick}
    >
      <div className="flex min-w-0 items-center gap-2.5">
        <img
          src={appIcon}
          alt=""
          draggable={false}
          className="h-9 w-9 shrink-0 select-none rounded-[10px] shadow-[0_6px_16px_-6px_var(--accent)]"
        />
        <div className="min-w-0 leading-tight">
          <div className="truncate text-[14px] font-semibold tracking-[-0.01em]">
            Wallpaper Rotator
          </div>
          <div className="truncate text-[11px] text-muted">Wallhaven 壁纸自动轮换</div>
        </div>
      </div>

      <div className="flex shrink-0 items-center gap-1.5">
        <div
          className={cn(
            "mr-1 flex items-center gap-1.5 rounded-full border border-border bg-field px-3 py-1.5 text-[12px] text-muted",
            !auto && "opacity-80",
          )}
          title={auto ? "距离下一次自动轮换" : "自动轮换已暂停"}
        >
          <Clock className="h-3.5 w-3.5" />
          <span>{auto ? "下次轮换" : "自动轮换"}</span>
          <span
            className={cn("font-medium tabular-nums", auto ? "text-foreground" : "text-warning")}
          >
            {countdownText}
          </span>
        </div>

        <Button
          variant="ghost"
          size="icon"
          onClick={onToggleTheme}
          title={theme === "dark" ? "切换到浅色主题" : "切换到深色主题"}
          aria-label="切换主题"
        >
          {theme === "dark" ? <Sun className="h-4 w-4" /> : <Moon className="h-4 w-4" />}
        </Button>

        <Button variant="secondary" size="sm" onClick={onOpenKey} className="gap-1.5">
          <KeyRound className="h-3.5 w-3.5" />
          <span>API key</span>
          <span
            className={cn("h-1.5 w-1.5 rounded-full", hasKey ? "bg-success" : "bg-warning")}
            title={hasKey ? "已保存密钥" : "未设置密钥"}
          />
        </Button>

        <div className="ml-1 flex items-center gap-0.5 border-l border-border pl-2">
          <button
            type="button"
            className={CAPTION_BUTTON}
            onClick={onMinimize}
            title="最小化"
            aria-label="最小化"
          >
            <Minus className="h-3.5 w-3.5" />
          </button>
          <button
            type="button"
            className={CAPTION_BUTTON}
            onClick={onToggleMaximize}
            title={maximized ? "还原窗口" : "最大化"}
            aria-label={maximized ? "还原窗口" : "最大化"}
          >
            {maximized ? <Copy className="h-3 w-3" /> : <Square className="h-3 w-3" />}
          </button>
          <button
            type="button"
            className={cn(CAPTION_BUTTON, "hover:bg-[#e5484d] hover:text-white")}
            onClick={onClose}
            title="关闭到托盘"
            aria-label="关闭到托盘"
          >
            <X className="h-4 w-4" />
          </button>
        </div>
      </div>
    </header>
  );
}
