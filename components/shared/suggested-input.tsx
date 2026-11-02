"use client";

import {
  useDeferredValue,
  useEffect,
  useId,
  useRef,
  useState,
  type ComponentProps,
} from "react";
import { useMutation, useQuery } from "convex/react";
import { toast } from "sonner";
import { api } from "@/convex/_generated/api";
import { useHousehold } from "@/lib/household-context";
import { EXPENSE_CATEGORIES, type ExpenseCategory } from "@/lib/constants";
import type { EntitySuggestion, SuggestionKind } from "@/lib/suggestions";
import { Input } from "@/components/ui/input";
import {
  Popover,
  PopoverAnchor,
  PopoverContent,
} from "@/components/ui/popover";
import { Button } from "@/components/ui/button";
import { useFormDialog } from "@/components/ui/dialog";
import { ExpenseCategoryIcon } from "@/components/accounting/expense-category-icon";

type SuggestedInputProps = Omit<
  ComponentProps<typeof Input>,
  "value" | "onSelect"
> & {
  value: string;
  kind: SuggestionKind;
  onSelect?: (suggestion: EntitySuggestion) => void;
  profile?: boolean;
  category?: string;
  defaultTitle?: string;
};

export function SuggestedInput({
  kind,
  value,
  onSelect,
  profile = false,
  category,
  defaultTitle,
  ...props
}: SuggestedInputProps) {
  const { household, membership } = useHousehold();
  const dialog = useFormDialog();
  const search = useDeferredValue(value.trim());
  const records = useQuery(
    api.suggestions.list,
    household && search ? { householdId: household._id, kind, search } : "skip",
  );
  const profiles = useQuery(
    api.profiles.suggest,
    household && (profile || ["expense", "bill", "document"].includes(kind))
      ? { householdId: household._id, search }
      : "skip",
  );
  const saveProfile = useMutation(api.profiles.save);
  const [focused, setFocused] = useState(false);
  const [active, setActive] = useState(-1);
  const [saving, setSaving] = useState(false);
  const inputRef = useRef<HTMLInputElement>(null);
  const listId = useId();
  const normalized = value.trim().toLowerCase();
  const candidates: EntitySuggestion[] = profile
    ? [
        ...(profiles ?? []).map((p) => ({
          title: p.name,
          profile: p.name,
          category: p.category,
        })),
        ...(records ?? [])
          .filter((e) => e.profile)
          .map((e) => ({ ...e, title: e.profile! })),
      ]
    : [
        ...(records ?? []),
        ...(profiles ?? []).map((p) => ({
          title: p.defaultTitle || p.name,
          profile: p.name,
          category: p.category,
        })),
      ];
  const seen = new Set<string>();
  const options = candidates
    .filter((item) => {
      const key = `${item.title.toLowerCase()}:${item.profile?.toLowerCase() ?? ""}`;
      if (seen.has(key)) return false;
      seen.add(key);
      return (
        normalized &&
        (item.title.toLowerCase().startsWith(normalized) ||
          item.profile?.toLowerCase().startsWith(normalized))
      );
    })
    .slice(0, 6);
  const open = focused && options.length > 0;
  useEffect(() => {
    if (open && active >= 0)
      document
        .getElementById(`${listId}-${active}`)
        ?.scrollIntoView({ block: "nearest" });
  }, [open, active, listId]);
  const select = (item: EntitySuggestion) => {
    onSelect?.(item);
    dialog?.setDirty(true);
    setFocused(false);
    setActive(-1);
    inputRef.current?.focus();
  };
  const canSave =
    profile &&
    normalized &&
    profiles !== undefined &&
    search === value.trim() &&
    !profiles.some((p) => p.normalizedName === normalized) &&
    ["admin", "adult"].includes(membership?.role ?? "");
  return (
    <div
      className="min-w-0 flex-1"
      onBlur={(event) => {
        if (!event.currentTarget.contains(event.relatedTarget as Node))
          setFocused(false);
      }}
    >
      <Popover
        open={open}
        onOpenChange={(next) => {
          if (!next) setFocused(false);
        }}
      >
        <PopoverAnchor asChild>
          <Input
            {...props}
            ref={inputRef}
            value={value}
            role="combobox"
            aria-autocomplete="list"
            aria-expanded={open}
            aria-controls={open ? listId : undefined}
            aria-activedescendant={
              open && options[active] ? `${listId}-${active}` : undefined
            }
            autoComplete="off"
            onFocus={(event) => {
              setFocused(true);
              props.onFocus?.(event);
            }}
            onChange={(event) => {
              setFocused(true);
              setActive(-1);
              props.onChange?.(event);
            }}
            onKeyDown={(event) => {
              if (open && ["ArrowDown", "ArrowUp"].includes(event.key)) {
                event.preventDefault();
                setActive((index) =>
                  event.key === "ArrowDown"
                    ? (index + 1) % options.length
                    : (index <= 0 ? options.length : index) - 1,
                );
              }
              if (open && event.key === "Enter" && options[active]) {
                event.preventDefault();
                select(options[active]);
              }
              if (open && event.key === "Escape") {
                event.preventDefault();
                event.stopPropagation();
                setFocused(false);
              }
              props.onKeyDown?.(event);
            }}
          />
        </PopoverAnchor>
        {open && (
          <PopoverContent
            id={listId}
            role="listbox"
            aria-label={
              profile ? "Matching profiles" : "Reuse an existing item"
            }
            align="start"
            sideOffset={6}
            onOpenAutoFocus={(event) => event.preventDefault()}
            onCloseAutoFocus={(event) => event.preventDefault()}
            onInteractOutside={(event) => {
              if (event.target === inputRef.current) event.preventDefault();
            }}
            className="grid max-h-52 w-[var(--radix-popover-trigger-width)] gap-1 overflow-y-auto rounded-xl border bg-popover p-1 text-popover-foreground animate-none!"
          >
            {options.map((item, index) => (
              <div
                key={`${item.title}:${item.profile}`}
                role="option"
                id={`${listId}-${index}`}
                aria-selected={active === index}
                onPointerDown={(event) => event.preventDefault()}
                onClick={() => select(item)}
                className={`flex cursor-pointer items-center gap-2 rounded-lg px-3 py-2 text-sm ${active === index ? "bg-muted" : "hover:bg-muted"}`}
              >
                {item.category && (
                  <ExpenseCategoryIcon category={item.category} />
                )}
                <span className="min-w-0">
                  <span className="block truncate font-medium">
                    {item.title}
                  </span>
                  <span className="block truncate text-xs text-muted-foreground">
                    {[
                      !profile && item.profile,
                      item.category || item.documentType || item.taskType,
                    ]
                      .filter(Boolean)
                      .join(" · ") || "Use this name"}
                  </span>
                </span>
              </div>
            ))}
          </PopoverContent>
        )}
      </Popover>
      {canSave && (
        <Button
          type="button"
          variant="ghost"
          size="sm"
          className="mt-1 max-w-full justify-start whitespace-normal text-left text-xs"
          disabled={saving || props.disabled}
          onClick={async () => {
            if (!household || saving) return;
            setSaving(true);
            try {
              await saveProfile({
                householdId: household._id,
                name: value.trim(),
                category: EXPENSE_CATEGORIES.includes(
                  category as ExpenseCategory,
                )
                  ? (category as ExpenseCategory)
                  : undefined,
                defaultTitle,
              });
              toast.success("Profile saved for your household");
            } catch (error) {
              toast.error(
                error instanceof Error
                  ? error.message
                  : "Could not save profile.",
              );
            } finally {
              setSaving(false);
            }
          }}
        >
          {saving
            ? "Saving profile…"
            : `Save “${value.trim()}” as a reusable profile`}
        </Button>
      )}
    </div>
  );
}
