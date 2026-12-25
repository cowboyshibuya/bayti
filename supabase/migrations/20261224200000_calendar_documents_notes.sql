-- Events: an end, whole days, and repeats. Repeats are worked out on the phone; `skips` holds the
-- days removed from a series.
alter table public.events
  add column ends_at timestamptz,
  add column all_day boolean not null default false,
  add column repeats text check (repeats in ('daily', 'weekly', 'biweekly', 'monthly', 'quarterly', 'yearly')),
  add column repeat_until date,
  add column skips date[] not null default '{}' check (cardinality(skips) <= 1000),
  add column note text not null default '' check (char_length(note) <= 2000),
  add constraint events_end_after_start check (ends_at >= starts_at);

-- Tasks: may have no date, and can repeat the way bills do.
alter table public.chores
  alter column due_on drop not null,
  add column repeats text check (repeats in ('daily', 'weekly', 'biweekly', 'monthly', 'quarterly', 'yearly')),
  add column repeat_day smallint check (repeat_day between 1 and 31),
  add column note text not null default '' check (char_length(note) <= 2000),
  add constraint chores_repeat_needs_date check (repeats is null or due_on is not null);

alter table public.bills add unique (household_id, id);

-- Every document is one PDF, stored at <household>/<document>.pdf and never replaced.
create table public.documents (
  id uuid primary key,
  household_id uuid not null references public.households on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 200),
  category text not null check (char_length(category) between 1 and 40),
  -- What the phone read in it, so it can be searched.
  content text not null default '' check (char_length(content) <= 20000),
  pages integer not null default 1 check (pages > 0),
  expires_on date,
  bill_id uuid,
  added_by uuid,
  rev bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  foreign key (household_id, bill_id) references public.bills (household_id, id),
  foreign key (household_id, added_by) references public.members (household_id, id)
);

create table public.notes (
  id uuid primary key,
  household_id uuid not null references public.households on delete cascade,
  content text not null check (char_length(btrim(content)) between 1 and 20000),
  pinned boolean not null default false,
  edited_at timestamptz not null,
  edited_by uuid,
  rev bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  foreign key (household_id, edited_by) references public.members (household_id, id)
);

do $$
declare t text;
begin
  foreach t in array array['documents', 'notes'] loop
    execute format('create trigger stamp before insert or update on public.%I for each row execute function private.stamp()', t);
    execute format('create index on public.%I (household_id, rev)', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy read on public.%I for select to authenticated using (private.my_role(household_id) is not null)', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select, insert, update on public.%I to authenticated', t);
  end loop;
end $$;

-- Documents belong to grown-ups, like money. Everyone but viewers can write notes.
create policy add on public.documents for insert to authenticated with check (private.my_role(household_id) in ('admin', 'adult'));
create policy change on public.documents for update to authenticated using (private.my_role(household_id) in ('admin', 'adult'));
create policy add on public.notes for insert to authenticated with check (private.my_role(household_id) in ('admin', 'adult', 'child'));
create policy change on public.notes for update to authenticated using (private.my_role(household_id) in ('admin', 'adult', 'child'));

-- Files --------------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('documents', 'documents', false, 26214400, array['application/pdf']);

-- My role in the household a file belongs to. Null for any path that isn't <household>/<document>.pdf.
create function private.my_role_for_file(path text) returns public.member_role
language sql stable security definer set search_path = '' as $$
  select case when path ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.pdf$'
    then private.my_role(split_part(path, '/', 1)::uuid) end
$$;
revoke execute on function private.my_role_for_file(text) from public, anon;
grant execute on function private.my_role_for_file(text) to authenticated;

-- No update policy: a file can be added or removed, never swapped for another.
create policy "documents: read" on storage.objects for select to authenticated
  using (bucket_id = 'documents' and private.my_role_for_file(name) is not null);
create policy "documents: add" on storage.objects for insert to authenticated
  with check (bucket_id = 'documents' and private.my_role_for_file(name) in ('admin', 'adult'));
create policy "documents: remove" on storage.objects for delete to authenticated
  using (bucket_id = 'documents' and private.my_role_for_file(name) in ('admin', 'adult'));
