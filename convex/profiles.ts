import { v } from "convex/values";
import { mutation, query } from "./_generated/server";
import {
  requireHouseholdMember,
  requireHouseholdRole,
} from "./lib/permissions";
import { ADULT_ROLES } from "./lib/constants";
import { expenseCategoryValidator } from "./lib/validators";

export const list = query({
  args: { householdId: v.id("households") },
  handler: async (ctx, { householdId }) => {
    await requireHouseholdMember(ctx, householdId);
    return await ctx.db
      .query("profiles")
      .withIndex("by_householdId_and_normalizedName", (q) =>
        q.eq("householdId", householdId),
      )
      .take(500);
  },
});

export const suggest = query({
  args: { householdId: v.id("households"), search: v.string() },
  handler: async (ctx, { householdId, search }) => {
    await requireHouseholdMember(ctx, householdId);
    const prefix = search.trim().toLowerCase().slice(0, 140);
    if (!prefix) return [];
    return await ctx.db
      .query("profiles")
      .withIndex("by_householdId_and_normalizedName", (q) =>
        q
          .eq("householdId", householdId)
          .gte("normalizedName", prefix)
          .lt("normalizedName", prefix + "\uffff"),
      )
      .take(20);
  },
});

export const save = mutation({
  args: {
    householdId: v.id("households"),
    profileId: v.optional(v.id("profiles")),
    name: v.string(),
    category: v.optional(expenseCategoryValidator),
    defaultTitle: v.optional(v.string()),
    email: v.optional(v.string()),
    phone: v.optional(v.string()),
    website: v.optional(v.string()),
    notes: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    await requireHouseholdRole(ctx, args.householdId, ADULT_ROLES);
    const name = args.name.trim();
    if (!name || name.length > 140)
      throw new Error("Profile name must be between 1 and 140 characters.");
    const normalizedName = name.toLowerCase();
    const duplicate = await ctx.db
      .query("profiles")
      .withIndex("by_householdId_and_normalizedName", (q) =>
        q
          .eq("householdId", args.householdId)
          .eq("normalizedName", normalizedName),
      )
      .unique();
    const existing = args.profileId
      ? await ctx.db.get(args.profileId)
      : duplicate;
    if (
      args.profileId &&
      (!existing || existing.householdId !== args.householdId)
    )
      throw new Error("Profile not found.");
    if (duplicate && duplicate._id !== existing?._id)
      throw new Error("A profile with this name already exists.");
    const optional = (text: string | undefined, max: number) => {
      if (text && text.length > max)
        throw new Error(`Profile details must be ${max} characters or fewer.`);
      return text?.trim() || undefined;
    };
    const details = {
      name,
      normalizedName,
      category: args.category,
      defaultTitle: optional(args.defaultTitle, 140),
      email: optional(args.email, 254),
      phone: optional(args.phone, 80),
      website: optional(args.website, 500),
      notes: optional(args.notes, 2000),
      updatedAt: Date.now(),
    };
    if (existing) {
      await ctx.db.patch(existing._id, details);
      return existing._id;
    }
    return await ctx.db.insert("profiles", {
      ...details,
      householdId: args.householdId,
      createdAt: Date.now(),
    });
  },
});

export const remove = mutation({
  args: { householdId: v.id("households"), profileId: v.id("profiles") },
  handler: async (ctx, args) => {
    await requireHouseholdRole(ctx, args.householdId, ADULT_ROLES);
    const profile = await ctx.db.get(args.profileId);
    if (!profile || profile.householdId !== args.householdId)
      throw new Error("Profile not found.");
    await ctx.db.delete(profile._id);
  },
});
