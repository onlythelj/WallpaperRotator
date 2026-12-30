import * as React from "react";
import { cn } from "../../lib/utils";

export const Input = React.forwardRef<
  HTMLInputElement,
  React.InputHTMLAttributes<HTMLInputElement>
>(({ className, ...props }, ref) => (
  <input
    ref={ref}
    className={cn(
      "h-9 w-full rounded-[10px] border border-border bg-field px-3 text-[13px] text-foreground outline-none transition-colors duration-150 placeholder:text-muted/70 hover:border-muted/40 focus-visible:border-accent/70 focus-visible:ring-2 focus-visible:ring-ring/35 disabled:pointer-events-none disabled:opacity-50",
      className,
    )}
    {...props}
  />
));
Input.displayName = "Input";
