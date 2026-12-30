import { AlertTriangle, ImageOff, Images, RefreshCw } from "lucide-react";
import { Button } from "./ui/button";
import { WallpaperCard } from "./WallpaperCard";
import type { WallpaperItem } from "../lib/bridge";

type ApplyingState = { id: string | null; auto: boolean } | null;

type ResultsGridProps = {
  items: WallpaperItem[];
  searching: boolean;
  error: string | null;
  applying: ApplyingState;
  searched: boolean;
  onPreview: (item: WallpaperItem) => void;
  onContextMenu: (item: WallpaperItem, x: number, y: number) => void;
  onRetry: () => void;
};

const GRID_CLASS = "grid grid-cols-[repeat(auto-fill,minmax(250px,1fr))] gap-4";

export function ResultsGrid({
  items,
  searching,
  error,
  applying,
  searched,
  onPreview,
  onContextMenu,
  onRetry,
}: ResultsGridProps) {
  if (searching) {
    return (
      <div className={GRID_CLASS} aria-busy="true" aria-label="正在加载壁纸">
        {Array.from({ length: 8 }).map((_, index) => (
          <div
            key={index}
            className="overflow-hidden rounded-[14px] border border-border bg-card"
          >
            <div className="wr-skeleton aspect-[16/10] w-full" />
            <div className="flex items-center justify-between px-3 py-2.5">
              <div className="wr-skeleton h-4 w-20 rounded-md" />
              <div className="wr-skeleton h-3 w-16 rounded-md" />
            </div>
          </div>
        ))}
      </div>
    );
  }

  if (error && items.length === 0) {
    return (
      <div className="flex min-h-[340px] flex-col items-center justify-center rounded-[14px] border border-destructive/35 bg-destructive/5 px-6 py-14 text-center">
        <div className="flex h-12 w-12 items-center justify-center rounded-2xl border border-destructive/30 bg-destructive/10 text-destructive">
          <AlertTriangle className="h-5 w-5" />
        </div>
        <h3 className="mt-4 text-[15px] font-medium">搜索失败</h3>
        <p className="mt-1.5 max-w-[420px] break-words text-[12.5px] leading-relaxed text-muted">
          {error}
        </p>
        <Button variant="secondary" size="sm" className="mt-5" onClick={onRetry}>
          <RefreshCw className="h-3.5 w-3.5" />
          重试
        </Button>
      </div>
    );
  }

  if (items.length === 0) {
    return (
      <div className="flex min-h-[340px] flex-col items-center justify-center rounded-[14px] border border-dashed border-border bg-panel/40 px-6 py-14 text-center">
        <div className="flex h-12 w-12 items-center justify-center rounded-2xl border border-border bg-field text-muted">
          {searched ? <ImageOff className="h-5 w-5" /> : <Images className="h-5 w-5" />}
        </div>
        <h3 className="mt-4 text-[15px] font-medium">
          {searched ? "没有符合条件的壁纸" : "开始挑选你的桌面壁纸"}
        </h3>
        <p className="mt-1.5 max-w-[380px] text-[12.5px] leading-relaxed text-muted">
          {searched
            ? "换个关键词，或者放宽分辨率、比例和分级筛选后再试一次。"
            : "输入关键词后按 Enter 搜索，或点「随机一批」来一组 Wallhaven 随机壁纸。"}
        </p>
      </div>
    );
  }

  const applyingLabel = applying?.id ? "正在应用…" : "正在挑选并应用…";

  return (
    <div className="flex flex-col gap-3">
      {error && (
        <div className="flex items-center justify-between gap-3 rounded-[12px] border border-destructive/35 bg-destructive/8 px-3.5 py-2.5 text-[12.5px] text-destructive">
          <span className="flex min-w-0 items-center gap-2">
            <AlertTriangle className="h-4 w-4 shrink-0" />
            <span className="truncate">{error}</span>
          </span>
          <Button variant="ghost" size="sm" onClick={onRetry} className="shrink-0 text-destructive">
            <RefreshCw className="h-3.5 w-3.5" />
            重试
          </Button>
        </div>
      )}

      <div className={GRID_CLASS}>
        {items.map((item, index) => (
          <WallpaperCard
            key={item.id}
            item={item}
            index={index}
            applying={applying?.id === item.id}
            applyingLabel={applyingLabel}
            onPreview={onPreview}
            onContextMenu={onContextMenu}
          />
        ))}
      </div>
    </div>
  );
}
