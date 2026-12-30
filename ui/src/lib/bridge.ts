export type SearchMode = "search" | "random";

export type SearchFilters = {
  keyword: string;
  category: string;
  purity: string;
  minres: string;
  ratio: string;
};

export type AppConfig = SearchFilters & {
  minutes: number;
  auto: boolean;
};

export type WallpaperItem = {
  id: string;
  width: number;
  height: number;
  previewUrl: string;
  imageUrl: string;
  pageUrl: string;
};

export type StatePayload = {
  config: AppConfig;
  hasKey: boolean;
  nextAt: number | null;
};

export type StatusLevel = "info" | "success" | "error";

export type HostMessage =
  | { type: "state"; state: StatePayload }
  | { type: "windowState"; maximized: boolean; active: boolean }
  | { type: "previewReady"; id: string; url: string }
  | { type: "previewFailed"; id: string; message: string }
  | { type: "searchStart"; mode: SearchMode; forAuto: boolean }
  | { type: "results"; mode: SearchMode; items: WallpaperItem[] }
  | { type: "searchFailed"; message: string }
  | { type: "applyStart"; id: string | null; auto: boolean }
  | { type: "applied"; id: string; message: string; auto: boolean }
  | { type: "applyFailed"; message: string }
  | { type: "status"; level: StatusLevel; message: string };

export type ClientCommand =
  | { type: "hello" }
  | { type: "search"; payload: SearchFilters & { mode: SearchMode } }
  | { type: "apply"; payload: { id: string } }
  | { type: "preview"; payload: { id: string } }
  | { type: "next" }
  | { type: "setConfig"; payload: { minutes: number; auto: boolean } }
  | { type: "saveKey"; payload: { key: string } }
  | { type: "clearKey" }
  | { type: "openExternal"; payload: { url: string } }
  | { type: "windowDrag" }
  | { type: "windowMinimize" }
  | { type: "windowToggleMaximize" }
  | { type: "windowClose" };

type WebViewBridge = {
  postMessage: (message: unknown) => void;
  addEventListener: (type: "message", listener: (event: MessageEvent) => void) => void;
  removeEventListener: (type: "message", listener: (event: MessageEvent) => void) => void;
};

function getWebView(): WebViewBridge | null {
  const host = (window as unknown as { chrome?: { webview?: WebViewBridge } }).chrome;
  return host?.webview ?? null;
}

export function hasHost(): boolean {
  return getWebView() !== null;
}

export function sendCommand(command: ClientCommand): boolean {
  const webview = getWebView();
  if (!webview) return false;
  webview.postMessage(command);
  return true;
}

export function onHostMessage(handler: (message: HostMessage) => void): () => void {
  const webview = getWebView();
  if (!webview) return () => {};
  const listener = (event: MessageEvent) => {
    const data = event.data as HostMessage | null;
    if (data && typeof data.type === "string") handler(data);
  };
  webview.addEventListener("message", listener);
  return () => webview.removeEventListener("message", listener);
}
