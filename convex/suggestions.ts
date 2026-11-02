import { v } from "convex/values";
import { query } from "./_generated/server";
import { requireHouseholdMember } from "./lib/permissions";
import type { EntitySuggestion } from "../lib/suggestions";

export const list = query({
  args: {
    householdId: v.id("households"),
    search: v.optional(v.string()),
    kind: v.union(
      v.literal("expense"),
      v.literal("bill"),
      v.literal("document"),
      v.literal("task"),
      v.literal("event"),
      v.literal("shoppingList"),
      v.literal("shoppingItem"),
      v.literal("reminder"),
      v.literal("folder"),
    ),
  },
  handler: async (ctx, { householdId, kind, search: input }) => {
    await requireHouseholdMember(ctx, householdId);
    const search = input?.trim().slice(0, 140);
    let items: EntitySuggestion[] = [];
    // Reuse household records without copying amounts, dates, owners, or payment state.
    switch (kind) {
      case "expense":
        items = (
          search
            ? [
                ...(await ctx.db
                  .query("expenses")
                  .withSearchIndex("suggest_title", (q) =>
                    q.search("title", search).eq("householdId", householdId),
                  )
                  .take(30)),
                ...(await ctx.db
                  .query("expenses")
                  .withSearchIndex("suggest_merchant", (q) =>
                    q.search("merchant", search).eq("householdId", householdId),
                  )
                  .take(30)),
              ]
            : await ctx.db
                .query("expenses")
                .withIndex("by_household", (q) =>
                  q.eq("householdId", householdId),
                )
                .order("desc")
                .take(500)
        ).map((e) => ({
          title: e.title,
          profile: e.merchant,
          category: e.category,
          paymentMethod: e.paymentMethod,
        }));
        break;
      case "bill":
        items = (
          search
            ? [
                ...(await ctx.db
                  .query("bills")
                  .withSearchIndex("suggest_title", (q) =>
                    q.search("title", search).eq("householdId", householdId),
                  )
                  .take(30)),
                ...(await ctx.db
                  .query("bills")
                  .withSearchIndex("suggest_provider", (q) =>
                    q.search("provider", search).eq("householdId", householdId),
                  )
                  .take(30)),
              ]
            : await ctx.db
                .query("bills")
                .withIndex("by_household", (q) =>
                  q.eq("householdId", householdId),
                )
                .order("desc")
                .take(500)
        ).map((e) => ({ title: e.title, profile: e.provider }));
        break;
      case "document":
        items = (
          search
            ? [
                ...(await ctx.db
                  .query("documents")
                  .withSearchIndex("suggest_title", (q) =>
                    q.search("title", search).eq("householdId", householdId),
                  )
                  .take(30)),
                ...(await ctx.db
                  .query("documents")
                  .withSearchIndex("suggest_vendor", (q) =>
                    q.search("vendor", search).eq("householdId", householdId),
                  )
                  .take(30)),
              ]
            : await ctx.db
                .query("documents")
                .withIndex("by_household", (q) =>
                  q.eq("householdId", householdId),
                )
                .order("desc")
                .take(500)
        ).map((e) => ({
          title: e.title,
          profile: e.vendor,
          documentType: e.documentType,
        }));
        break;
      case "task":
        items = (
          search
            ? [
                ...(await ctx.db
                  .query("tasks")
                  .withSearchIndex("suggest_title", (q) =>
                    q.search("title", search).eq("householdId", householdId),
                  )
                  .take(30)),
              ]
            : await ctx.db
                .query("tasks")
                .withIndex("by_household", (q) =>
                  q.eq("householdId", householdId),
                )
                .order("desc")
                .take(500)
        ).map((e) => ({ title: e.title, taskType: e.taskType }));
        break;
      case "event":
        items = (
          search
            ? [
                ...(await ctx.db
                  .query("events")
                  .withSearchIndex("suggest_title", (q) =>
                    q.search("title", search).eq("householdId", householdId),
                  )
                  .take(30)),
              ]
            : await ctx.db
                .query("events")
                .withIndex("by_household", (q) =>
                  q.eq("householdId", householdId),
                )
                .order("desc")
                .take(500)
        ).map((e) => ({ title: e.title, location: e.location }));
        break;
      case "shoppingList":
        items = (
          search
            ? [
                ...(await ctx.db
                  .query("shoppingLists")
                  .withSearchIndex("suggest_name", (q) =>
                    q.search("name", search).eq("householdId", householdId),
                  )
                  .take(30)),
              ]
            : await ctx.db
                .query("shoppingLists")
                .withIndex("by_household", (q) =>
                  q.eq("householdId", householdId),
                )
                .order("desc")
                .take(500)
        ).map((e) => ({ title: e.name }));
        break;
      case "folder":
        items = (
          search
            ? [
                ...(await ctx.db
                  .query("documentFolders")
                  .withSearchIndex("suggest_name", (q) =>
                    q.search("name", search).eq("householdId", householdId),
                  )
                  .take(30)),
              ]
            : await ctx.db
                .query("documentFolders")
                .withIndex("by_household", (q) =>
                  q.eq("householdId", householdId),
                )
                .take(500)
        ).map((e) => ({ title: e.name }));
        break;
      case "reminder":
        items = (
          search
            ? [
                ...(await ctx.db
                  .query("reminders")
                  .withSearchIndex("suggest_title", (q) =>
                    q.search("title", search).eq("householdId", householdId),
                  )
                  .take(30)),
              ]
            : await ctx.db
                .query("reminders")
                .withIndex("by_household", (q) =>
                  q.eq("householdId", householdId),
                )
                .order("desc")
                .take(500)
        ).map((e) => ({ title: e.title ?? "" }));
        break;
      case "shoppingItem": {
        const lists = ctx.db
          .query("shoppingLists")
          .withIndex("by_household", (q) => q.eq("householdId", householdId))
          .order("desc");
        for await (const list of lists) {
          const rows = search
            ? await ctx.db
                .query("shoppingItems")
                .withSearchIndex("suggest_name", (q) =>
                  q.search("name", search).eq("shoppingListId", list._id),
                )
                .take(30)
            : await ctx.db
                .query("shoppingItems")
                .withIndex("by_shopping_list", (q) =>
                  q.eq("shoppingListId", list._id),
                )
                .order("desc")
                .take(50);
          items.push(
            ...rows.map((e) => ({
              title: e.name,
              category: e.category,
              quantity: e.quantity,
            })),
          );
          if (items.length >= 30) break;
        }
      }
    }
    const unique = new Map<string, EntitySuggestion>();
    for (const item of items) {
      const key = `${item.title.toLowerCase()}:${item.profile?.toLowerCase() ?? ""}`;
      if (item.title && !unique.has(key)) unique.set(key, item);
    }
    return [...unique.values()];
  },
});
