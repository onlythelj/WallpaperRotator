import { Search, Shuffle, SkipForward } from "lucide-react";
import { Button } from "./ui/button";
import { Input } from "./ui/input";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "./ui/select";
import { Switch } from "./ui/switch";
import type { SearchFilters } from "../lib/bridge";

type ControlPanelProps = {
  filters: SearchFilters;
  onFilterChange: (field: keyof SearchFilters, value: string) => void;
  onSearch: () => void;
  onRandom: () => void;
  auto: boolean;
  onToggleAuto: (value: boolean) => void;
  minutes: number;
  onMinutesChange: (value: number) => void;
  onSaveMinutes: () => void;
  onNext: () => void;
  busy: boolean;
};

const CATEGORY_OPTIONS = [
  { value: "111", label: "全部分类" },
  { value: "100", label: "通用" },
  { value: "010", label: "动漫" },
  { value: "001", label: "人物" },
];

const PURITY_OPTIONS = [
  { value: "100", label: "仅 SFW" },
  { value: "110", label: "SFW + Sketchy" },
  { value: "111", label: "全部（NSFW）" },
];

const MINRES_OPTIONS = [
  { value: "any", label: "分辨率不限" },
  { value: "1920x1080", label: "≥ 1080p" },
  { value: "2560x1440", label: "≥ 1440p" },
  { value: "3840x2160", label: "≥ 4K" },
];

const RATIO_OPTIONS = [
  { value: "any", label: "比例不限" },
  { value: "16x9", label: "16:9" },
  { value: "16x10", label: "16:10" },
  { value: "21x9", label: "21:9" },
];

export function ControlPanel({
  filters,
  onFilterChange,
  onSearch,
  onRandom,
  auto,
  onToggleAuto,
  minutes,
  onMinutesChange,
  onSaveMinutes,
  onNext,
  busy,
}: ControlPanelProps) {
  const minresValue = filters.minres === "" ? "any" : filters.minres;
  const ratioValue = filters.ratio === "" ? "any" : filters.ratio;

  return (
    <section className="rounded-[14px] border border-border bg-panel p-3.5">
      <div className="flex flex-wrap items-center gap-2">
        <div className="relative min-w-[220px] flex-1">
          <Search className="pointer-events-none absolute left-3 top-1/2 h-3.5 w-3.5 -translate-y-1/2 text-muted" />
          <Input
            value={filters.keyword}
            onChange={(event) => onFilterChange("keyword", event.target.value)}
            onKeyDown={(event) => {
              if (event.key === "Enter" && !busy) onSearch();
            }}
            placeholder="输入关键词，例如：mountain lake"
            className="pl-9"
            disabled={busy}
            aria-label="关键词"
            maxLength={120}
          />
        </div>

        <Select
          value={filters.category}
          onValueChange={(value) => onFilterChange("category", value)}
          disabled={busy}
        >
          <SelectTrigger className="w-[126px]" aria-label="分类">
            <SelectValue />
          </SelectTrigger>
          <SelectContent>
            {CATEGORY_OPTIONS.map((option) => (
              <SelectItem key={option.value} value={option.value}>
                {option.label}
              </SelectItem>
            ))}
          </SelectContent>
        </Select>

        <Select
          value={filters.purity}
          onValueChange={(value) => onFilterChange("purity", value)}
          disabled={busy}
        >
          <SelectTrigger className="w-[152px]" aria-label="内容分级">
            <SelectValue />
          </SelectTrigger>
          <SelectContent>
            {PURITY_OPTIONS.map((option) => (
              <SelectItem key={option.value} value={option.value}>
                {option.label}
              </SelectItem>
            ))}
          </SelectContent>
        </Select>

        <Select
          value={minresValue}
          onValueChange={(value) => onFilterChange("minres", value === "any" ? "" : value)}
          disabled={busy}
        >
          <SelectTrigger className="w-[132px]" aria-label="最低分辨率">
            <SelectValue />
          </SelectTrigger>
          <SelectContent>
            {MINRES_OPTIONS.map((option) => (
              <SelectItem key={option.value} value={option.value}>
                {option.label}
              </SelectItem>
            ))}
          </SelectContent>
        </Select>

        <Select
          value={ratioValue}
          onValueChange={(value) => onFilterChange("ratio", value === "any" ? "" : value)}
          disabled={busy}
        >
          <SelectTrigger className="w-[112px]" aria-label="宽高比">
            <SelectValue />
          </SelectTrigger>
          <SelectContent>
            {RATIO_OPTIONS.map((option) => (
              <SelectItem key={option.value} value={option.value}>
                {option.label}
              </SelectItem>
            ))}
          </SelectContent>
        </Select>

        <Button variant="primary" onClick={onSearch} disabled={busy} className="px-4">
          <Search className="h-3.5 w-3.5" />
          搜索
        </Button>
        <Button variant="secondary" onClick={onRandom} disabled={busy}>
          <Shuffle className="h-3.5 w-3.5" />
          随机一批
        </Button>
      </div>

      <div className="mt-3 flex flex-wrap items-center justify-between gap-3 border-t border-border/70 pt-3">
        <div className="flex flex-wrap items-center gap-4">
          <label className="flex cursor-pointer items-center gap-2 text-[13px]">
            <Switch
              checked={auto}
              onCheckedChange={onToggleAuto}
              disabled={busy}
              aria-label="自动轮换"
            />
            <span>自动轮换</span>
          </label>

          <div className="flex items-center gap-1.5 text-[13px] text-muted">
            <span>每</span>
            <Input
              type="number"
              min={1}
              max={1440}
              value={minutes}
              onChange={(event) => onMinutesChange(Number(event.target.value))}
              onKeyDown={(event) => {
                if (event.key === "Enter" && !busy) onSaveMinutes();
              }}
              disabled={busy}
              className="h-8 w-[68px] px-2 text-center tabular-nums"
              aria-label="轮换间隔（分钟）"
            />
            <span>分钟</span>
            <Button variant="ghost" size="sm" onClick={onSaveMinutes} disabled={busy}>
              应用
            </Button>
          </div>
        </div>

        <Button variant="secondary" size="sm" onClick={onNext} disabled={busy}>
          <SkipForward className="h-3.5 w-3.5" />
          下一张
        </Button>
      </div>
    </section>
  );
}
