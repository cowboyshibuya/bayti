-- Bills can repeat, and remember who paid them.
--
-- Paying a repeating bill makes the phone add the next one, with an id derived from the
-- paid bill, so two people ticking the same bill still end up with a single next bill.
alter table public.bills
  add column paid_by uuid,
  add column repeats text check (repeats in ('weekly', 'monthly', 'quarterly', 'yearly')),
  -- The day of the month it's meant to fall on: a bill due on the 31st goes 28 Feb, then 31 March.
  add column repeat_day smallint check (repeat_day between 1 and 31),
  add foreign key (household_id, paid_by) references public.members (household_id, id);
