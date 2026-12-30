import { useState, type FormEvent } from "react";
import { KeyRound, ShieldCheck } from "lucide-react";
import { Button } from "./ui/button";
import {
  Dialog,
  DialogClose,
  DialogContent,
  DialogDescription,
  DialogTitle,
} from "./ui/dialog";
import { Input } from "./ui/input";

type ApiKeyDialogProps = {
  open: boolean;
  hasKey: boolean;
  onOpenChange: (open: boolean) => void;
  onSave: (key: string) => void;
  onClear: () => void;
};

export function ApiKeyDialog({
  open,
  hasKey,
  onOpenChange,
  onSave,
  onClear,
}: ApiKeyDialogProps) {
  const [value, setValue] = useState("");

  const handleOpenChange = (nextOpen: boolean) => {
    if (!nextOpen) setValue("");
    onOpenChange(nextOpen);
  };

  const handleSubmit = (event: FormEvent) => {
    event.preventDefault();
    const trimmed = value.trim();
    if (!trimmed) return;
    onSave(trimmed);
    handleOpenChange(false);
  };

  return (
    <Dialog open={open} onOpenChange={handleOpenChange}>
      <DialogContent>
        <div className="flex items-start gap-3">
          <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-[10px] bg-accent-soft text-accent">
            <KeyRound className="h-4 w-4" />
          </div>
          <div className="min-w-0 flex-1">
            <DialogTitle>Wallhaven API key</DialogTitle>
            <DialogDescription className="mt-1">
              NSFW 搜索需要 API key。已保存的密钥不会回显，留空保存则保持原样。
            </DialogDescription>
          </div>
        </div>

        <form onSubmit={handleSubmit} className="mt-5 space-y-3">
          <Input
            type="password"
            autoComplete="off"
            spellCheck={false}
            value={value}
            onChange={(event) => setValue(event.target.value)}
            placeholder={hasKey ? "已保存密钥，输入新密钥可替换" : "粘贴你的 Wallhaven API key"}
            autoFocus
            aria-label="Wallhaven API key"
          />

          <p className="flex items-start gap-1.5 text-[11.5px] leading-relaxed text-muted">
            <ShieldCheck className="mt-0.5 h-3.5 w-3.5 shrink-0 text-success" />
            密钥通过 Windows DPAPI 加密保存在本机，仅当前 Windows 用户可解密，只会发送给 Wallhaven。
          </p>

          <div className="flex items-center justify-between pt-1">
            {hasKey ? (
              <Button
                type="button"
                variant="danger"
                size="sm"
                onClick={() => {
                  onClear();
                  handleOpenChange(false);
                }}
              >
                清除已保存密钥
              </Button>
            ) : (
              <span />
            )}
            <div className="flex gap-2">
              <DialogClose asChild>
                <Button type="button" variant="ghost" size="sm">
                  取消
                </Button>
              </DialogClose>
              <Button type="submit" variant="primary" size="sm" disabled={!value.trim()}>
                保存密钥
              </Button>
            </div>
          </div>
        </form>
      </DialogContent>
    </Dialog>
  );
}
