"use client";

import { motion } from "framer-motion";
import { RecordPages } from "@/components/shared/record-pages";
import {
  Table,
  TableHeader,
  TableBody,
  TableRow,
  TableHead,
  TableCell,
} from "@/components/ui/table";

import { useCurrencyFormatter } from "@/lib/use-currency-formatter";
import { formatDate } from "@/lib/dates";
import { cn } from "@/lib/utils";

export function ProjectionsPanel({
  projections,
}: {
  projections: {
    monthLabel: string;
    year: number;
    month: number;
    upcomingBills: {
      title: string;
      amountExpected?: number;
      currency: string;
      dueAt: number;
      status: string;
      isProjected: boolean;
    }[];
    projectedTotal: number;
    actualTotal: number;
  }[];
}) {
  const formatCurrency = useCurrencyFormatter();
  if (projections.length === 0) {
    return (
      <div className="rounded-xl border border-dashed bg-muted/30 p-6 text-center text-sm text-muted-foreground">
        No upcoming projections available.
      </div>
    );
  }

  return (
    <div className="grid gap-4">
      {projections.map((month, mIndex) => (
        <motion.div
          key={`${month.year}-${month.month}`}
          initial={{ opacity: 0, y: 8 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ delay: mIndex * 0.06 }}
          className="rounded-xl border bg-card p-4 [box-shadow:var(--shadow-card)]"
        >
          <div className="flex flex-wrap items-center justify-between gap-2">
            <h3 className="text-sm font-semibold">
              {month.monthLabel} {month.year}
            </h3>
            <div className="flex items-center gap-3 text-xs">
              <span className="text-muted-foreground">
                {month.upcomingBills.length} bills
              </span>
              {month.projectedTotal > 0 && (
                <span className="font-medium text-warning">
                  {formatCurrency(month.projectedTotal)}
                </span>
              )}
            </div>
          </div>

          <div className="mt-3 grid min-w-0 gap-3">
            <RecordPages
              key={`${month.year}-${month.month}`}
              items={month.upcomingBills}
              date={(bill) => bill.dueAt}
              defaultGroup
            >
              {(bills) => (
                <Table>
                  <TableHeader>
                    <TableRow>
                      <TableHead>Bill</TableHead>
                      <TableHead>Due date</TableHead>
                      <TableHead>Forecast</TableHead>
                      <TableHead>Amount</TableHead>
                    </TableRow>
                  </TableHeader>
                  <TableBody>
                    {bills.map((bill, index) => (
                      <TableRow key={`${bill.title}-${index}`}>
                        <TableCell
                          className={cn(
                            "max-w-72 truncate font-medium",
                            bill.isProjected && "text-muted-foreground",
                          )}
                        >
                          {bill.title}
                        </TableCell>
                        <TableCell className="whitespace-nowrap">
                          {formatDate(bill.dueAt)}
                        </TableCell>
                        <TableCell>
                          {bill.isProjected ? "Projected" : "Scheduled"}
                        </TableCell>
                        <TableCell className="whitespace-nowrap tabular-nums">
                          {bill.amountExpected === undefined
                            ? "—"
                            : formatCurrency(
                                bill.amountExpected,
                                bill.currency,
                              )}
                        </TableCell>
                      </TableRow>
                    ))}
                  </TableBody>
                </Table>
              )}
            </RecordPages>
          </div>
        </motion.div>
      ))}
    </div>
  );
}
