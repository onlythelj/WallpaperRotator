import { useEffect, useRef, useState } from "react";
import { ApiKeyDialog } from "./components/ApiKeyDialog";
import { CardContextMenu } from "./components/CardContextMenu";
import { ControlPanel } from "./components/ControlPanel";
import { Header } from "./components/Header";
import { ImageLightbox } from "./components/ImageLightbox";
import { ResultsGrid } from "./components/ResultsGrid";
import { StatusBar } from "./components/StatusBar";
import {
  hasHost,
  onHostMessage,
  sendCommand,
  type HostMessage,
  type SearchFilters,
  type SearchMode,
  type StatusLevel,
  type WallpaperItem,
} from "./lib/bridge";
import { clampMinutes, formatCountdown } from "./lib/utils";

type Theme = "dark" | "light";
type Status = { level: StatusLevel; message: string };
type Applying = { id: string | null; auto: boolean } | null;
type ContextMenuState = { item: WallpaperItem; x: number; y: number } | null;

const DEFAULT_FILTERS: SearchFilters = {
  keyword: "",
  category: "111",
  purity: "100",
  minres: "1920x1080",
  ratio: "16x9",
};

export default function App() {
  const [theme, setTheme] = useState<Theme>(() =>
    document.documentElement.classList.contains("dark") ? "dark" : "light",
  );
  const [filters, setFilters] = useState<SearchFilters>(DEFAULT_FILTERS);
  const [minutes, setMinutes] = useState(30);
  const [auto, setAuto] = useState(true);
  const [hasKey, setHasKey] = useState(false);
  const [nextAt, setNextAt] = useState<number | null>(null);
  const [items, setItems] = useState<WallpaperItem[]>([]);
  const [searching, setSearching] = useState(false);
  const [applying, setApplying] = useState<Applying>(null);
  const [error, setError] = useState<string | null>(null);
  const [status, setStatus] = useState<Status>(() =>
    hasHost()
      ? { level: "info", message: "就绪" }
      : { level: "error", message: "未检测到桌面宿主，当前为浏览器预览模式。" },
  );
  const [searched, setSearched] = useState(false);
  const [keyDialogOpen, setKeyDialogOpen] = useState(false);
  const [contextMenu, setContextMenu] = useState<ContextMenuState>(null);
  const [previewItem, setPreviewItem] = useState<WallpaperItem | null>(null);
  const [maximized, setMaximized] = useState(false);
  const [windowActive, setWindowActive] = useState(true);
  const [now, setNow] = useState(() => Date.now());
  const syncedRef = useRef(false);

  useEffect(() => {
    const off = onHostMessage((message: HostMessage) => {
      switch (message.type) {
        case "state": {
          const { config, hasKey: keySet, nextAt: next } = message.state;
          setHasKey(keySet);
          setNextAt(next);
          setAuto(config.auto);
          if (!syncedRef.current) {
            syncedRef.current = true;
            setFilters({
              keyword: config.keyword,
              category: config.category,
              purity: config.purity,
              minres: config.minres,
              ratio: config.ratio,
            });
            setMinutes(config.minutes);
          }
          break;
        }
        case "windowState":
          setMaximized(message.maximized);
          setWindowActive(message.active !== false);
          break;
        case "searchStart":
          setSearching(true);
          setError(null);
          setSearched(true);
          setContextMenu(null);
          if (!message.forAuto) {
            setItems([]);
            setApplying(null);
            setPreviewItem(null);
          }
          break;
        case "results": {
          const list = Array.isArray(message.items)
            ? message.items
            : message.items
              ? [message.items]
              : [];
          setItems(list);
          setSearching(false);
          setError(null);
          setApplying(null);
          setSearched(true);
          setContextMenu(null);
          break;
        }
        case "searchFailed":
          setSearching(false);
          setApplying(null);
          setError(message.message);
          setContextMenu(null);
          break;
        case "applyStart":
          setApplying({ id: message.id, auto: message.auto });
          setSearching(false);
          setError(null);
          break;
        case "applied":
          setApplying(null);
          setSearching(false);
          break;
        case "applyFailed":
          setApplying(null);
          setSearching(false);
          break;
        case "status":
          setStatus({ level: message.level, message: message.message });
          break;
      }
    });

    if (hasHost()) sendCommand({ type: "hello" });
    return off;
  }, []);

  useEffect(() => {
    if (!auto) return;
    const kick = window.setTimeout(() => setNow(Date.now()), 0);
    const timer = window.setInterval(() => setNow(Date.now()), 1000);
    return () => {
      window.clearTimeout(kick);
      window.clearInterval(timer);
    };
  }, [auto, nextAt]);

  const busy = searching || applying !== null;
  const countdownText = !auto ? "已暂停" : nextAt ? formatCountdown(nextAt - now) : "--:--";

  const handleFilterChange = (field: keyof SearchFilters, value: string) => {
    setFilters((prev) => ({ ...prev, [field]: value }));
  };

  const startSearch = (mode: SearchMode) => {
    if (busy) return;
    sendCommand({ type: "search", payload: { ...filters, mode } });
  };

  const handleApply = (id: string) => {
    if (busy) return;
    sendCommand({ type: "apply", payload: { id } });
  };

  const handleNext = () => {
    if (busy) return;
    sendCommand({ type: "next" });
  };

  const handleSaveMinutes = () => {
    if (busy) return;
    const clamped = clampMinutes(minutes);
    setMinutes(clamped);
    sendCommand({ type: "setConfig", payload: { minutes: clamped, auto } });
  };

  const handleToggleAuto = (value: boolean) => {
    if (busy) return;
    setAuto(value);
    sendCommand({
      type: "setConfig",
      payload: { minutes: clampMinutes(minutes), auto: value },
    });
  };

  const handleSaveKey = (key: string) => {
    sendCommand({ type: "saveKey", payload: { key } });
  };

  const handleClearKey = () => {
    sendCommand({ type: "clearKey" });
  };

  const handleOpenExternal = (url: string) => {
    sendCommand({ type: "openExternal", payload: { url } });
  };

  const handleCardContextMenu = (item: WallpaperItem, x: number, y: number) => {
    setContextMenu({ item, x, y });
  };

  const closeContextMenu = () => {
    setContextMenu(null);
  };

  const handleWindowDrag = () => {
    sendCommand({ type: "windowDrag" });
  };
  const handleWindowMinimize = () => {
    sendCommand({ type: "windowMinimize" });
  };
  const handleWindowToggleMaximize = () => {
    sendCommand({ type: "windowToggleMaximize" });
  };
  const handleWindowClose = () => {
    sendCommand({ type: "windowClose" });
  };

  const handleRetry = () => {
    startSearch("search");
  };

  const toggleTheme = () => {
    const next: Theme = theme === "dark" ? "light" : "dark";
    setTheme(next);
    document.documentElement.classList.toggle("dark", next === "dark");
    try {
      localStorage.setItem("wr-theme", next);
    } catch {
      /* storage may be unavailable */
    }
  };

  return (
    <div className="relative flex h-full flex-col overflow-hidden">
      <div className="wr-hero-glow pointer-events-none absolute inset-x-0 top-0 h-[220px]" />

      <Header
        hasKey={hasKey}
        auto={auto}
        countdownText={countdownText}
        theme={theme}
        maximized={maximized}
        onToggleTheme={toggleTheme}
        onOpenKey={() => setKeyDialogOpen(true)}
        onDragStart={handleWindowDrag}
        onMinimize={handleWindowMinimize}
        onToggleMaximize={handleWindowToggleMaximize}
        onClose={handleWindowClose}
      />

      <main className="relative flex-1 overflow-y-auto">
        <div className="mx-auto flex w-full max-w-[1440px] flex-col gap-4 px-5 py-4">
          <ControlPanel
            filters={filters}
            onFilterChange={handleFilterChange}
            onSearch={() => startSearch("search")}
            onRandom={() => startSearch("random")}
            auto={auto}
            onToggleAuto={handleToggleAuto}
            minutes={minutes}
            onMinutesChange={setMinutes}
            onSaveMinutes={handleSaveMinutes}
            onNext={handleNext}
            busy={busy}
          />

          <ResultsGrid
            items={items}
            searching={searching}
            error={error}
            applying={applying}
            searched={searched}
            onPreview={setPreviewItem}
            onContextMenu={handleCardContextMenu}
            onRetry={handleRetry}
          />
        </div>
      </main>

      <StatusBar level={status.level} message={status.message} busy={busy} count={items.length} />

      <ImageLightbox
        item={previewItem}
        onClose={() => setPreviewItem(null)}
        onOpenExternal={handleOpenExternal}
      />

      {contextMenu && (
        <CardContextMenu
          key={`${contextMenu.item.id}-${contextMenu.x}-${contextMenu.y}`}
          item={contextMenu.item}
          x={contextMenu.x}
          y={contextMenu.y}
          disabled={busy}
          onApply={handleApply}
          onOpen={handleOpenExternal}
          onClose={closeContextMenu}
        />
      )}

      <ApiKeyDialog
        open={keyDialogOpen}
        hasKey={hasKey}
        onOpenChange={setKeyDialogOpen}
        onSave={handleSaveKey}
        onClear={handleClearKey}
      />

      {!maximized && <div aria-hidden data-active={windowActive} className="wr-window-frame" />}
    </div>
  );
}
