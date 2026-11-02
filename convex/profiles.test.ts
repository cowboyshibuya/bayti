/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { expect, test } from "vitest";
import schema from "./schema";
import { api } from "./_generated/api";
const modules = import.meta.glob("./**/*.ts");

async function setup() {
  const t = convexTest(schema, modules);
  const ids = await t.run(async (ctx) => {
    const userId = await ctx.db.insert("users", {
      name: "Alex",
      email: "profile-tests@example.test",
    });
    const viewerId = await ctx.db.insert("users", { name: "Viewer" });
    const outsiderId = await ctx.db.insert("users", { name: "Outsider" });
    const householdId = await ctx.db.insert("households", {
      name: "Home",
      createdByUserId: userId,
      inviteCode: "PROFILE1",
      createdAt: 1,
      updatedAt: 1,
    });
    const otherHouseholdId = await ctx.db.insert("households", {
      name: "Other home",
      createdByUserId: outsiderId,
      inviteCode: "PROFILE2",
      createdAt: 1,
      updatedAt: 1,
    });
    for (const member of [
      { userId, role: "adult" as const, householdId },
      { userId: viewerId, role: "viewer" as const, householdId },
      {
        userId: outsiderId,
        role: "admin" as const,
        householdId: otherHouseholdId,
      },
    ])
      await ctx.db.insert("householdMembers", {
        ...member,
        createdAt: 1,
        updatedAt: 1,
      });
    return { userId, viewerId, outsiderId, householdId, otherHouseholdId };
  });
  return {
    ...ids,
    t,
    actor: t.withIdentity({ subject: `${ids.userId}|session` }),
    viewer: t.withIdentity({ subject: `${ids.viewerId}|session` }),
    outsider: t.withIdentity({ subject: `${ids.outsiderId}|session` }),
  };
}

test("profiles deduplicate names without case or whitespace, and are shared across financial forms", async () => {
  const { actor, householdId } = await setup();
  const profileId = await actor.mutation(api.profiles.save, {
    householdId,
    name: " Carrefour ",
    category: "Groceries",
    defaultTitle: "Weekly groceries",
    email: " contact@example.test ",
  });
  expect(
    await actor.mutation(api.profiles.save, {
      householdId,
      name: "CARREFOUR",
      category: "Groceries",
    }),
  ).toBe(profileId);
  const profiles = await actor.query(api.profiles.list, { householdId });
  expect(profiles).toHaveLength(1);
  expect(profiles[0]).toMatchObject({
    normalizedName: "carrefour",
    category: "Groceries",
  });
});

test("viewers can read profiles but cannot save or delete; outsiders cannot read or change another household", async () => {
  const { actor, viewer, outsider, householdId, otherHouseholdId } =
    await setup();
  const profileId = await actor.mutation(api.profiles.save, {
    householdId,
    name: "Carrefour",
  });
  expect(await viewer.query(api.profiles.list, { householdId })).toHaveLength(
    1,
  );
  await expect(
    viewer.mutation(api.profiles.save, { householdId, name: "New" }),
  ).rejects.toThrow("permission");
  await expect(
    viewer.mutation(api.profiles.remove, { householdId, profileId }),
  ).rejects.toThrow("permission");
  await expect(
    outsider.query(api.profiles.list, { householdId }),
  ).rejects.toThrow("membership");
  await expect(
    outsider.query(api.suggestions.list, { householdId, kind: "expense" }),
  ).rejects.toThrow("membership");
  await expect(
    outsider.mutation(api.profiles.save, {
      householdId: otherHouseholdId,
      profileId,
      name: "Stolen",
    }),
  ).rejects.toThrow("not found");
  await expect(
    outsider.mutation(api.profiles.remove, {
      householdId: otherHouseholdId,
      profileId,
    }),
  ).rejects.toThrow("not found");
});

test("profile edits reject duplicate names and deletion preserves original expenses", async () => {
  const { actor, householdId } = await setup();
  const first = await actor.mutation(api.profiles.save, {
    householdId,
    name: "Carrefour",
  });
  const second = await actor.mutation(api.profiles.save, {
    householdId,
    name: "Aldi",
  });
  await expect(
    actor.mutation(api.profiles.save, {
      householdId,
      profileId: second,
      name: " carrefour ",
    }),
  ).rejects.toThrow("already exists");
  const expenseId = await actor.mutation(api.expenses.create, {
    householdId,
    title: "Carrefour",
    merchant: "Carrefour",
    category: "Groceries",
    amount: 25,
    spentAt: 1000,
  });
  await actor.mutation(api.profiles.remove, { householdId, profileId: first });
  expect(
    await actor.query(api.expenses.get, { householdId, expenseId }),
  ).toMatchObject({ title: "Carrefour", merchant: "Carrefour", amount: 25 });
});

test("suggestions reuse title, profile and type without copying stale amounts, dates or payment state", async () => {
  const { actor, outsider, householdId, otherHouseholdId } = await setup();
  await actor.mutation(api.expenses.create, {
    householdId,
    title: "Carrefour",
    merchant: "Carrefour",
    category: "Groceries",
    amount: 25,
    spentAt: 1000,
    paymentMethod: "Card",
  });
  await actor.mutation(api.expenses.create, {
    householdId,
    title: "Carrefour",
    merchant: "Carrefour",
    category: "Groceries",
    amount: 35,
    spentAt: 2000,
  });
  await outsider.mutation(api.expenses.create, {
    householdId: otherHouseholdId,
    title: "Confidential",
    category: "Health",
    amount: 90,
    spentAt: 1000,
  });
  expect(
    await actor.query(api.suggestions.list, { householdId, kind: "expense" }),
  ).toEqual([
    { title: "Carrefour", profile: "Carrefour", category: "Groceries" },
  ]);
  await actor.mutation(api.bills.create, {
    householdId,
    title: "Internet",
    provider: "ISP",
    status: "paid",
    amountExpected: 50,
  });
  expect(
    await actor.query(api.suggestions.list, { householdId, kind: "bill" }),
  ).toEqual([{ title: "Internet", profile: "ISP" }]);
});

test("shopping suggestions only use lists belonging to the active household", async () => {
  const { actor, outsider, householdId, otherHouseholdId } = await setup();
  const mine = await actor.mutation(api.shopping.createList, {
    householdId,
    name: "Weekly",
  });
  const other = await outsider.mutation(api.shopping.createList, {
    householdId: otherHouseholdId,
    name: "Private",
  });
  await actor.mutation(api.shopping.addItem, {
    householdId,
    listId: mine,
    name: "Apples",
    quantity: "6",
  });
  await outsider.mutation(api.shopping.addItem, {
    householdId: otherHouseholdId,
    listId: other,
    name: "Secret",
  });
  expect(
    await actor.query(api.suggestions.list, {
      householdId,
      kind: "shoppingItem",
    }),
  ).toEqual([{ title: "Apples", quantity: "6" }]);
});

test("resetting a household removes its saved profiles without affecting another household", async () => {
  const { t, actor, outsider, userId, householdId, otherHouseholdId } =
    await setup();
  await t.run(async (ctx) => {
    const membership = await ctx.db
      .query("householdMembers")
      .withIndex("by_household_user", (q) =>
        q.eq("householdId", householdId).eq("userId", userId),
      )
      .unique();
    await ctx.db.patch(membership!._id, { role: "admin" });
  });
  await actor.mutation(api.profiles.save, { householdId, name: "Mine" });
  await outsider.mutation(api.profiles.save, {
    householdId: otherHouseholdId,
    name: "Theirs",
  });
  await actor.mutation(api.households.resetHouseholdData, {
    householdId,
    confirmationName: "Home",
  });
  expect(await actor.query(api.profiles.list, { householdId })).toEqual([]);
  expect(
    await outsider.query(api.profiles.list, { householdId: otherHouseholdId }),
  ).toHaveLength(1);
});

test("title search finds older entries beyond the recent-record window", async () => {
  const { t, actor, userId, householdId } = await setup();
  await actor.mutation(api.expenses.create, {
    householdId,
    title: "Carrefour",
    merchant: "Carrefour",
    category: "Groceries",
    amount: 25,
    spentAt: 1000,
  });
  await t.run(async (ctx) => {
    for (let i = 0; i < 505; i++)
      await ctx.db.insert("expenses", {
        householdId,
        title: `Other ${i}`,
        merchant: "",
        amount: 1,
        currency: "EUR",
        spentAt: i,
        category: "Household",
        createdByUserId: userId,
        createdAt: i + 1,
        updatedAt: i + 1,
      });
  });
  expect(
    await actor.query(api.suggestions.list, {
      householdId,
      kind: "expense",
      search: "Carrefour",
    }),
  ).toEqual([
    { title: "Carrefour", profile: "Carrefour", category: "Groceries" },
  ]);
});
