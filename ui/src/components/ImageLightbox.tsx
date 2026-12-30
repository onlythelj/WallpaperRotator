import { useEffect, useState } from "react";
import * as DialogPrimitive from "@radix-ui/react-dialog";
import { ExternalLink, ImageOff, Loader2, X } from "lucide-react";
import { onHostMessage, sendCommand, type WallpaperItem } from "../lib/bridge";
import { Button } from "./ui/button";
import { cn } from "../lib/utils";

type ImageLightboxProps = {
  item: WallpaperItem | null;
  onClose: () => void;
  onOpenExternal: (url: string) => void;
};

export function ImageLightbox({ item, onClose, onOpenExternal }: ImageLightboxProps) {
  return (
    <DialogPrimitive.Root
      open={item !== null}
      onOpenChange={(open) => {
        if (!open) onClose();
      }}
    >
      <DialogPrimitive.Portal>
        <DialogPrimitive.Overlay className="wr-overlay fixed inset-0 z-40 bg-black/80" />
        <DialogPrimitive.Content
          aria-describedby={undefined}
          className="wr-lightbox fixed left-1/2 top-1/2 z-50 flex w-[min(94vw,1240px)] flex-col gap-3 outline-none"
        >
          {item && <LightboxBody key={item.id} item={item} onOpenExternal={onOpenExternal} />}
        </DialogPrimitive.Content>
      </DialogPrimitive.Portal>
    </DialogPrimitive.Root>
  );
}

function LightboxBody({
  item,
  onOpenExternal,
}: {
  item: WallpaperItem;
  onOpenExternal: (url: string) => void;
}) {
  const [status, setStatus] = useState<"loading" | "loaded" | "error">("loading");
  const [src, setSrc] = useState<string | null>(null);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [attempt, setAttempt] = useState(0);

  // The host downloads the original (reusing the cache used by "set as wallpaper")
  // and returns a local virtual-host URL, so previews do not depend on the page's
  // own network path to the image CDN.
  useEffect(() => {
    const off = onHostMessage((message) => {
      if (message.type === "previewReady" && message.id === item.id) {
        setSrc(message.url);
      } else if (message.type === "previewFailed" && message.id === item.id) {
        setErrorMessage(message.message);
        setStatus("error");
      }
    });
    sendCommand({ type: "preview", payload: { id: item.id } });
    return off;
  }, [item.id, attempt]);

  const retry = () => {
    setStatus("loading");
    setSrc(null);
    setErrorMessage(null);
    setAttempt((count) => count + 1);
  };

  return (
    <>
      <DialogPrimitive.Title className="sr-only">原图预览 {item.id}</DialogPrimitive.Title>

      <div className="flex items-center justify-between gap-4 text-white">
        <div className="flex min-w-0 items-center gap-2 text-[12px] text-white/80">
          <span className="rounded-md border border-white/15 bg-black/45 px-1.5 py-0.5 tabular-nums">
            {item.width} × {item.height}
          </span>
          <span className="truncate text-white/70">{item.id}</span>
          <span className="hidden text-white/45 sm:inline">· 右键缩略图可设为壁纸</span>
        </div>
        <DialogPrimitive.Close asChild>
          <button
            type="button"
            aria-label="关闭预览"
            title="关闭预览 (Esc)"
            className="flex h-8 w-8 shrink-0 cursor-pointer items-center justify-center rounded-full border border-white/15 bg-black/45 text-white/85 outline-none transition-colors duration-150 hover:bg-black/70 hover:text-white focus-visible:ring-2 focus-visible:ring-white/60"
          >
            <X className="h-4 w-4" />
          </button>
        </DialogPrimitive.Close>
      </div>

      <div className="flex max-h-[calc(92vh-44px)] w-full items-center justify-center">
        {status === "loading" && (
          <div className="relative flex max-h-[calc(88vh-44px)] items-center justify-center">
            <img
              src={item.previewUrl}
              alt=""
              aria-hidden
              draggable={false}
              className="max-h-[84vh] max-w-full rounded-xl object-contain opacity-30"
            />
            <div className="absolute flex items-center gap-2 rounded-full bg-black/65 px-3.5 py-2 text-[12px] text-white">
              <Loader2 className="h-3.5 w-3.5 animate-spin" />
              正在加载原图…
            </div>
          </div>
        )}

        {status === "error" && (
          <div className="flex w-[360px] flex-col items-center gap-3 rounded-2xl border border-white/10 bg-[#151b26] px-6 py-8 text-center text-white shadow-[0_24px_64px_-16px_rgba(0,0,0,0.7)]">
            <ImageOff className="h-6 w-6 text-white/70" />
            <div className="text-[13px]">原图加载失败</div>
            <div className="max-w-[300px] break-words text-[11px] leading-relaxed text-white/55">
              {errorMessage ?? "可能是网络不稳定或图片已不可用。"}
            </div>
            <div className="flex gap-2">
              <Button variant="secondary" size="sm" onClick={retry}>
                重试
              </Button>
              <Button variant="secondary" size="sm" onClick={() => onOpenExternal(item.pageUrl)}>
                <ExternalLink className="h-3.5 w-3.5" />
                在 Wallhaven 打开
              </Button>
            </div>
          </div>
        )}

        {src && (
          <img
            key={src}
            src={src}
            alt={item.id}
            draggable={false}
            onLoad={() => setStatus("loaded")}
            onError={() => setStatus("error")}
            className={cn(
              "max-h-[calc(92vh-44px)] max-w-full rounded-xl object-contain shadow-[0_30px_80px_-24px_rgba(0,0,0,0.85)]",
              status === "loaded" ? "block" : "hidden",
            )}
          />
        )}
      </div>
    </>
  );
}
