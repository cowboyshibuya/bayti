import {
  ShoppingBasket,
  Zap,
  House,
  Bus,
  GraduationCap,
  HeartPulse,
  Armchair,
  Utensils,
  Repeat,
  Wrench,
  ShieldCheck,
  Plane,
  Gift,
  WalletCards,
  type LucideIcon,
} from "lucide-react";
const icons: Record<string, LucideIcon> = {
  Groceries: ShoppingBasket,
  Utilities: Zap,
  "Rent/Mortgage": House,
  Transport: Bus,
  Education: GraduationCap,
  Health: HeartPulse,
  Household: Armchair,
  "Eating Out": Utensils,
  Subscriptions: Repeat,
  Repairs: Wrench,
  Insurance: ShieldCheck,
  Travel: Plane,
  Gifts: Gift,
};
export function ExpenseCategoryIcon({
  category,
  className = "size-4 shrink-0 text-muted-foreground",
}: {
  category: string;
  className?: string;
}) {
  const Icon = icons[category] ?? WalletCards;
  return <Icon aria-hidden="true" className={className} />;
}
