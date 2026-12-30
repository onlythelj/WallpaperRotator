import { useState } from "react";
import { motion } from "motion/react";
import { ImageOff, Loader2, ZoomIn } from "lucide-react";
import type { WallpaperItem } from "../lib/bridge";
import { cn } from "../lib/utils";

type WallpaperCardProps = {
  item: WallpaperItem;
  index: number;
  applying: boolean;
  applyingLabel: string;
  onPreview: (item: WallpaperItem) => void;
  onContextMenu: (item: WallpaperItem, x: number, y: number) => void;
};

export function WallpaperCard({
  item,
  index,
  applying,
  applyingLabel,
  onPreview,
  onContextMenu,
}: WallpaperCardProps) {
  const [loaded, setLoaded] = useState(false);
  const [failed, setFailed] = useState(false);

  return (
    <motion.article
      initial={{ opacity: 0, y: 10 }}
      animate={{ opacity: 1, y: 0 }}
      transition={{
        duration: 0.28,
        ease: [0.16, 1, 0.3, 1],
        delay: Math.min(index * 0.025, 0.25),
      }}
      className="group relative flex flex-col overflow-hidden rounded-[14px] border border-border bg-card transition-[border-color,translate,box-shadow] duration-200 hover:-translate-y-0.5 hover:border-accent/45 hover:shadow-[0_14px_30px_-18px_rgba(0,0,0,0.55)]"
      onContextMenu={(event) => {
        event.preventDefault();
        onContextMenu(item, event.clientX, event.clientY);
      }}
    >
      <button
        type="button"
        onClick={() => onPreview(item)}
        disabled={applying}
        aria-label={`查看原图 ${item.id}`}
        className="relative block aspect-[16/10] w-full cursor-pointer overflow-hidden bg-field outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring/60 disabled:cursor-default"
      >
        {!loaded && !failed && <div className="wr-skeleton absolute inset-0" />}
        {failed ? (
          <div className="flex h-full w-full flex-col items-center justify-center gap-1.5 text-muted">
            <ImageOff className="h-5 w-5" />
            <span className="text-[11px]">缩略图加载失败</span>
          </div>
        ) : (
          <img
            src={item.previewUrl}
            alt={item.id}
            loading="lazy"
            draggable={false}
            onLoad={() => setLoaded(true)}
            onError={() => setFailed(true)}
            className={cn(
              "h-full w-full object-cover transition-[opacity,scale] duration-500 group-hover:scale-[1.035]",
              loaded ? "opacity-100" : "opacity-0",
            )}
          />
        )}

        <div className="pointer-events-none absolute inset-0 flex items-end bg-gradient-to-t from-black/70 via-black/0 to-black/0 opacity-0 transition-opacity duration-200 group-hover:opacity-100">
          <div className="flex w-full items-center justify-between p-3 text-[12px] font-medium text-white">
            <span className="inline-flex items-center gap-1.5">
              <ZoomIn className="h-3.5 w-3.5" />
              点击查看大图
            </span>
          </div>
        </div>

        {applying && (
          <div className="absolute inset-0 flex flex-col items-center justify-center gap-2 bg-black/60 text-white">
            <Loader2 className="h-5 w-5 animate-spin" />
            <span className="text-[12px]">{applyingLabel}</span>
          </div>
        )}
      </button>

      <div className="flex items-center justify-between gap-2 px-3 py-2.5">
        <span className="rounded-md border border-border bg-field px-1.5 py-0.5 text-[11px] tabular-nums text-muted">
          {item.width} × {item.height}
        </span>
        <span className="max-w-[150px] truncate text-[11px] text-muted/80">{item.id}</span>
      </div>
    </motion.article>
  );
}
