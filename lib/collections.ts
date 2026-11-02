export function dateGroupKey(timestamp?: number) {
  if (timestamp === undefined) return "No date";
  const d = new Date(timestamp);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}

export function paginateItems<T>(items: T[], page: number, pageSize: number) {
  const pageCount = Math.max(1, Math.ceil(items.length / pageSize));
  const currentPage = Math.min(Math.max(1, page), pageCount);
  return {
    pageCount,
    currentPage,
    items: items.slice((currentPage - 1) * pageSize, currentPage * pageSize),
  };
}
