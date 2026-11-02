"use client";

import { EntityCollection } from "@/components/shared/entity-collection";
import { WalletCards } from "lucide-react";

import { Doc } from "@/convex/_generated/dataModel";
import { EmptyState } from "@/components/shared/empty-state";
import {
  Table,
  TableHeader,
  TableBody,
  TableRow,
  TableHead,
  TableCell,
} from "@/components/ui/table";
import { EntityEditButton } from "@/components/shared/entity-edit-button";
import { ExpenseCategoryIcon } from "./expense-category-icon";
import { formatCurrency } from "@/lib/formatters";
import { formatDate } from "@/lib/dates";
import { Button } from "@/components/ui/button";

export function ExpenseList({
  expenses,
  emptyTitle = "No expenses found",
  emptyDescription = "Log an expense to start tracking household spending.",
  onRemove,
}: {
  expenses: Doc<"expenses">[];
  emptyTitle?: string;
  emptyDescription?: string;
  onRemove?: (expense: Doc<"expenses">) => void;
}) {
  return (
    <EntityCollection
      items={expenses}
      date={(item) => item.spentAt}
      defaultDescending={true}
      amount
    >
      {(visible) =>
        visible.length === 0 ? (
          <EmptyState
            icon={WalletCards}
            title={emptyTitle}
            description={emptyDescription}
          />
        ) : (
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>Expense</TableHead>
                <TableHead>Category</TableHead>
                <TableHead>Date</TableHead>
                <TableHead>Amount</TableHead>
                {onRemove && (
                  <TableHead>
                    <span className="sr-only">Actions</span>
                  </TableHead>
                )}
              </TableRow>
            </TableHeader>
            <TableBody>
              {visible.map((expense) => (
                <TableRow key={expense._id}>
                  <TableCell className="max-w-72">
                    <EntityEditButton
                      entity={{ kind: "expense", value: expense }}
                      className="flex w-full items-center gap-2 text-left font-medium hover:underline"
                    >
                      <ExpenseCategoryIcon category={expense.category} />
                      <span className="truncate">{expense.title}</span>
                    </EntityEditButton>
                    {expense.merchant && (
                      <p className="mt-1 truncate text-xs text-muted-foreground">
                        {expense.merchant}
                      </p>
                    )}
                  </TableCell>
                  <TableCell>{expense.category}</TableCell>
                  <TableCell className="whitespace-nowrap">
                    {formatDate(expense.spentAt)}
                  </TableCell>
                  <TableCell className="whitespace-nowrap font-medium tabular-nums">
                    {formatCurrency(expense.amount, expense.currency)}
                  </TableCell>
                  {onRemove && (
                    <TableCell>
                      <Button
                        variant="ghost"
                        size="sm"
                        aria-label={`Remove ${expense.title}`}
                        onClick={() => onRemove(expense)}
                      >
                        Remove
                      </Button>
                    </TableCell>
                  )}
                </TableRow>
              ))}
            </TableBody>
          </Table>
        )
      }
    </EntityCollection>
  );
}
