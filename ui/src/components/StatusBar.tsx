import { AlertCircle, CheckCircle2, Info, Loader2 } from "lucide-react";
import type { StatusLevel } from "../lib/bridge";
import { cn } from "../lib/utils";

type StatusBarProps = {
  level: StatusLevel;
  message: string;
  busy: boolean;
  count: number;
};

export function StatusBar({ level, message, busy, count }: StatusBarProps) {
  const icon = busy ? (
    <Loader2 className="h-3.5 w-3.5 shrink-0 animate-spin text-accent" />
  ) : level === "error" ? (
    <AlertCircle className="h-3.5 w-3.5 shrink-0 text-destructive" />
  ) : level === "success" ? (
    <CheckCircle2 className="h-3.5 w-3.5 shrink-0 text-success" />
  ) : (
    <Info className="h-3.5 w-3.5 shrink-0 text-muted" />
  );

  return (
    <footer className="flex h-9 shrink-0 items-center justify-between gap-3 border-t border-border bg-panel px-4 text-[12px]">
      <div className="flex min-w-0 items-center gap-2">
        {icon}
        <span
          className={cn(
            "truncate",
            level === "error" ? "text-destructive" : "text-muted",
          )}
          title={message}
        >
          {message}
        </span>
      </div>
      {count > 0 && (
        <span className="shrink-0 tabular-nums text-muted/80">共 {count} 张</span>
      )}
    </footer>
  );
}
