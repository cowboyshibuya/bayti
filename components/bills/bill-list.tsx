"use client";

import { EntityCollection } from "@/components/shared/entity-collection";
import { ReceiptText } from "lucide-react";

import type { Doc } from "@/convex/_generated/dataModel";
import { EmptyState } from "@/components/shared/empty-state";
import type { MemberWithUser } from "@/components/shared/member-display";
import { findMemberByUserId } from "@/components/shared/member-display";
import {
  Table,
  TableHeader,
  TableBody,
  TableRow,
  TableHead,
  TableCell,
} from "@/components/ui/table";
import { EntityEditButton } from "@/components/shared/entity-edit-button";
import { MemberDisplay } from "@/components/shared/member-display";
import { BillStatusBadge } from "./bill-status-badge";
import { formatCurrency } from "@/lib/formatters";
import { formatDate } from "@/lib/dates";
import { Button } from "@/components/ui/button";
import { useState } from "react";
import { toast } from "sonner";

export function BillList({
  bills,
  dateMode = "due",
  emptyTitle = "No bills found",
  emptyDescription = "Create a bill to start tracking household payments.",
  members = [],
  onMarkPaid,
}: {
  bills: Doc<"bills">[];
  dateMode?: "due" | "paid";
  emptyTitle?: string;
  emptyDescription?: string;
  members?: MemberWithUser[];
  onMarkPaid?: (bill: Doc<"bills">) => void | Promise<unknown>;
}) {
  const [paying, setPaying] = useState<string | null>(null);
  return (
    <EntityCollection
      items={bills}
      date={(item) => (dateMode === "paid" ? item.paidAt : item.dueAt)}
      dateLabel={dateMode === "paid" ? "Paid on" : "Due date"}
      defaultDescending={dateMode === "paid"}
      amount
    >
      {(visible) =>
        visible.length === 0 ? (
          <EmptyState
            icon={ReceiptText}
            title={emptyTitle}
            description={emptyDescription}
          />
        ) : (
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>Bill</TableHead>
                <TableHead>Status</TableHead>
                <TableHead>
                  {dateMode === "paid" ? "Paid on" : "Due date"}
                </TableHead>
                <TableHead>Owner</TableHead>
                <TableHead>Amount</TableHead>
                <TableHead>
                  <span className="sr-only">Actions</span>
                </TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {visible.map((bill) => (
                <TableRow key={bill._id}>
                  <TableCell className="max-w-72">
                    <EntityEditButton
                      entity={{ kind: "bill", value: bill }}
                      href={`/bills/${bill._id}`}
                      className="block w-full truncate text-left font-medium hover:underline"
                    >
                      {bill.title}
                    </EntityEditButton>
                    {bill.provider && (
                      <p className="mt-1 truncate text-xs text-muted-foreground">
                        {bill.provider}
                      </p>
                    )}
                  </TableCell>
                  <TableCell>
                    <BillStatusBadge status={bill.status} />
                  </TableCell>
                  <TableCell className="whitespace-nowrap">
                    {formatDate(dateMode === "paid" ? bill.paidAt : bill.dueAt)}
                  </TableCell>
                  <TableCell>
                    {bill.ownerUserId ? (
                      <MemberDisplay
                        member={findMemberByUserId(members, bill.ownerUserId)}
                      />
                    ) : (
                      <span className="text-muted-foreground">Unassigned</span>
                    )}
                  </TableCell>
                  <TableCell className="whitespace-nowrap font-medium tabular-nums">
                    {bill.amountExpected === undefined
                      ? "—"
                      : formatCurrency(bill.amountExpected, bill.currency)}
                  </TableCell>
                  <TableCell>
                    {onMarkPaid &&
                      !["paid", "cancelled"].includes(bill.status) && (
                        <Button
                          size="sm"
                          variant="outline"
                          disabled={paying !== null}
                          onClick={async () => {
                            setPaying(bill._id);
                            try {
                              await onMarkPaid(bill);
                            } catch (error) {
                              toast.error(
                                error instanceof Error
                                  ? error.message
                                  : "Could not mark bill paid.",
                              );
                            } finally {
                              setPaying(null);
                            }
                          }}
                        >
                          {paying === bill._id ? "Saving…" : "Mark paid"}
                        </Button>
                      )}
                  </TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        )
      }
    </EntityCollection>
  );
}
