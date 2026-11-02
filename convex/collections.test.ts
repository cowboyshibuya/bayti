import { expect, test } from "vitest";
import { dateGroupKey, paginateItems } from "../lib/collections";

test("pagination covers every filtered record exactly once and clamps after deletions", () => {
  const rows = Array.from({ length: 47 }, (_, i) => i);
  expect(
    [1, 2, 3].flatMap((page) => paginateItems(rows, page, 20).items),
  ).toEqual(rows);
  expect(paginateItems(rows.slice(0, 10), 3, 20)).toEqual({
    currentPage: 1,
    pageCount: 1,
    items: rows.slice(0, 10),
  });
  expect(paginateItems([], 1, 20)).toEqual({
    currentPage: 1,
    pageCount: 1,
    items: [],
  });
});

test("date grouping distinguishes local calendar days and keeps missing dates separate", () => {
  const morning = new Date(2026, 9, 31, 1).getTime();
  const evening = new Date(2026, 9, 31, 23).getTime();
  expect(dateGroupKey(morning)).toBe("2026-10-31");
  expect(dateGroupKey(morning)).toBe(dateGroupKey(evening));
  expect(dateGroupKey(new Date(2026, 10, 1).getTime())).toBe("2026-11-01");
  expect(dateGroupKey()).toBe("No date");
});
