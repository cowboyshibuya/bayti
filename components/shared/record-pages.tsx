"use client";

import { useState, type ReactNode } from "react";
import { Button } from "@/components/ui/button";
import { dateGroupKey, paginateItems } from "@/lib/collections";

/** Page after filtering and sorting, so totals and date groups match the current view. */
export function RecordPages<T>({
  items,
  date,
  children,
  defaultGroup = false,
  grouped,
  onGroupChange,
  totalItems,
  currentPage,
  pageSize,
  onPageChange,
  onPageSizeChange,
}: {
  items: T[];
  date: (item: T) => number | undefined;
  children: (items: T[]) => ReactNode;
  defaultGroup?: boolean;
  grouped?: boolean;
  onGroupChange?: (grouped: boolean) => void;
  totalItems?: number;
  currentPage?: number;
  pageSize?: number;
  onPageChange?: (page: number) => void;
  onPageSizeChange?: (size: number) => void;
}) {
  const [localPage, setLocalPage] = useState(1);
  const [localSize, setLocalSize] = useState(20);
  const size = pageSize ?? localSize;
  const pageNumber = currentPage ?? localPage;
  const setPageNumber = onPageChange ?? setLocalPage;
  const setSize = onPageSizeChange ?? setLocalSize;
  const total = totalItems ?? items.length;
  const [localGroup, setLocalGroup] = useState(defaultGroup);
  const groupByDate = grouped ?? localGroup;
  const setGroupByDate = onGroupChange ?? setLocalGroup;
  const page =
    totalItems === undefined
      ? paginateItems(items, pageNumber, size)
      : {
          items,
          currentPage: pageNumber,
          pageCount: Math.max(1, Math.ceil(total / size)),
        };
  const groups = new Map<string, T[]>();
  for (const item of page.items) {
    const key = dateGroupKey(date(item));
    groups.set(key, [...(groups.get(key) ?? []), item]);
  }
  return (
    <>
      <div className="flex flex-wrap items-center justify-between gap-3 text-sm">
        <label className="flex items-center gap-2">
          <input
            type="checkbox"
            checked={groupByDate}
            onChange={(event) => setGroupByDate(event.target.checked)}
          />
          Group by date
        </label>
        <label className="flex items-center gap-2">
          Rows per page
          <select
            aria-label="Rows per page"
            className="h-10 rounded-xl border bg-card px-3 text-base sm:text-sm"
            value={size}
            onChange={(event) => {
              setSize(Number(event.target.value));
              if (!onPageSizeChange) setPageNumber(1);
            }}
          >
            {[10, 20, 50, 100].map((size) => (
              <option key={size} value={size}>
                {size}
              </option>
            ))}
          </select>
        </label>
      </div>
      {groupByDate && page.items.length > 0
        ? [...groups].map(([key, entries]) => (
            <section key={key} className="grid min-w-0 gap-2">
              <h3 className="text-sm font-semibold text-muted-foreground">
                {key === "No date"
                  ? key
                  : new Date(`${key}T12:00:00`).toLocaleDateString(undefined, {
                      weekday: "long",
                      day: "numeric",
                      month: "long",
                      year: "numeric",
                    })}
                <span className="ml-2 font-normal">· {entries.length}</span>
              </h3>
              {children(entries)}
            </section>
          ))
        : children(page.items)}
      <nav
        aria-label="List pagination"
        className="flex flex-wrap items-center justify-between gap-3 text-sm"
      >
        <p role="status" className="text-muted-foreground">
          {total ? (page.currentPage - 1) * size + 1 : 0}–
          {Math.min(page.currentPage * size, total)} of {total}
        </p>
        <div className="flex items-center gap-3">
          <Button
            variant="outline"
            disabled={page.currentPage <= 1}
            onClick={() => setPageNumber(page.currentPage - 1)}
          >
            Previous
          </Button>
          <span>
            Page {page.currentPage} of {page.pageCount}
          </span>
          <Button
            variant="outline"
            disabled={page.currentPage >= page.pageCount}
            onClick={() => setPageNumber(page.currentPage + 1)}
          >
            Next
          </Button>
        </div>
      </nav>
    </>
  );
}
