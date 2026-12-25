-- Bayti foundation: households, members, invites, and the synced household tables.
--
-- Sync model: every synced row carries `rev`, taken from a counter on its household.
-- Bumping the counter locks the household row until commit, so revs become visible in
-- order and a phone can safely ask for "everything after rev N". Rows are never hard
-- deleted by clients; `deleted_at` tells the other phones to drop them.

create schema if not exists private;
grant usage on schema private to authenticated;

create type public.member_role as enum ('admin', 'adult', 'child', 'viewer');

create table public.households (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 1 and 60),
  currency text not null default 'EUR' check (currency ~ '^[A-Z]{3}$'),
  budget_cents bigint check (budget_cents > 0),
  rev bigint not null default 0,
  created_at timestamptz not null default now()
);

create table public.members (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households on delete cascade,
  user_id uuid references auth.users on delete set null,
  name text not null check (char_length(btrim(name)) between 1 and 40),
  color smallint not null default 0 check (color between 0 and 5),
  role public.member_role not null,
  rev bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (household_id, id)
);
create unique index members_one_per_user on public.members (household_id, user_id);
create index members_by_user on public.members (user_id);

create table private.invites (
  code text primary key,
  household_id uuid not null references public.households on delete cascade,
  role public.member_role not null,
  expires_at timestamptz not null default now() + interval '7 days'
);

create table public.expenses (
  id uuid primary key,
  household_id uuid not null references public.households on delete cascade,
  amount_cents bigint not null check (amount_cents > 0),
  category text not null check (char_length(category) between 1 and 40),
  note text not null default '' check (char_length(note) <= 500),
  spent_on date not null,
  paid_by uuid not null,
  rev bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  foreign key (household_id, paid_by) references public.members (household_id, id)
);

create table public.bills (
  id uuid primary key,
  household_id uuid not null references public.households on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 200),
  amount_cents bigint not null check (amount_cents > 0),
  due_on date not null,
  paid_at timestamptz,
  rev bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table public.events (
  id uuid primary key,
  household_id uuid not null references public.households on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 200),
  starts_at timestamptz not null,
  place text not null default '' check (char_length(place) <= 200),
  member_id uuid,
  rev bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  foreign key (household_id, member_id) references public.members (household_id, id)
);

create table public.chores (
  id uuid primary key,
  household_id uuid not null references public.households on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 200),
  due_on date not null,
  member_id uuid,
  done_at timestamptz,
  rev bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  foreign key (household_id, member_id) references public.members (household_id, id)
);

create table public.shopping_items (
  id uuid primary key,
  household_id uuid not null references public.households on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 200),
  done_at timestamptz,
  rev bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

-- Who am I in this household? Null when not a (current) member.
create function private.my_role(household uuid) returns public.member_role
language sql stable security definer set search_path = '' as $$
  select role from public.members
  where household_id = household and user_id = (select auth.uid()) and deleted_at is null
$$;

create function private.stamp() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    if new.household_id <> old.household_id then
      raise exception 'household_is_fixed' using errcode = '42501';
    end if;
    new.created_at := old.created_at;
  end if;
  new.updated_at := now();
  update public.households set rev = rev + 1 where id = new.household_id returning rev into new.rev;
  return new;
end $$;

create function private.stamp_household() returns trigger
language plpgsql set search_path = '' as $$
begin
  if (new.name, new.currency, new.budget_cents) is distinct from (old.name, old.currency, old.budget_cents) then
    new.rev := old.rev + 1;
  end if;
  return new;
end $$;
create trigger stamp before update on public.households for each row execute function private.stamp_household();

-- Same shape for every synced table: stamp, index for pulling, RLS, no hard deletes.
do $$
declare t text;
begin
  foreach t in array array['members', 'expenses', 'bills', 'events', 'chores', 'shopping_items'] loop
    execute format('create trigger stamp before insert or update on public.%I for each row execute function private.stamp()', t);
    execute format('create index on public.%I (household_id, rev)', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy read on public.%I for select to authenticated using (private.my_role(household_id) is not null)', t);
  end loop;

  -- Money belongs to grown-ups; children can still tick tasks and fill the shopping list.
  foreach t in array array['expenses', 'bills'] loop
    execute format($p$create policy add on public.%I for insert to authenticated with check (private.my_role(household_id) in ('admin', 'adult'))$p$, t);
    execute format($p$create policy change on public.%I for update to authenticated using (private.my_role(household_id) in ('admin', 'adult'))$p$, t);
  end loop;
  foreach t in array array['events', 'chores', 'shopping_items'] loop
    execute format($p$create policy add on public.%I for insert to authenticated with check (private.my_role(household_id) in ('admin', 'adult', 'child'))$p$, t);
    execute format($p$create policy change on public.%I for update to authenticated using (private.my_role(household_id) in ('admin', 'adult', 'child'))$p$, t);
  end loop;
end $$;

alter table public.households enable row level security;
create policy read on public.households for select to authenticated using (private.my_role(id) is not null);
create policy change on public.households for update to authenticated using (private.my_role(id) in ('admin', 'adult'));

revoke all on all tables in schema public from anon, authenticated;
grant select on public.households, public.members, public.expenses, public.bills, public.events, public.chores, public.shopping_items to authenticated;
grant insert, update on public.expenses, public.bills, public.events, public.chores, public.shopping_items to authenticated;
grant update (name, budget_cents) on public.households to authenticated;

-- Membership only ever changes through these functions. ---------------------------------

create function public.create_household(household_name text, my_name text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare h uuid;
begin
  if auth.uid() is null then raise exception 'not_signed_in' using errcode = '42501'; end if;
  insert into public.households (name) values (btrim(household_name)) returning id into h;
  insert into public.members (household_id, user_id, name, role) values (h, auth.uid(), btrim(my_name), 'admin');
  return h;
end $$;

create function public.create_invite(household uuid, invite_role public.member_role)
returns table (code text, expires_at timestamptz)
language plpgsql security definer set search_path = '' as $$
declare
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; -- 32 letters, none look alike
  bytes bytea := extensions.gen_random_bytes(8);
  new_code text := '';
begin
  if private.my_role(household) is distinct from 'admin' then raise exception 'admins_only' using errcode = '42501'; end if;
  for i in 0..7 loop
    new_code := new_code || substr(alphabet, get_byte(bytes, i) % 32 + 1, 1);
  end loop;
  delete from private.invites i where i.expires_at < now();
  return query insert into private.invites as i (code, household_id, role) values (new_code, household, invite_role)
    returning i.code, i.expires_at;
end $$;

-- One code lets one person in.
create function public.join_household(invite_code text, my_name text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare inv private.invites;
begin
  if auth.uid() is null then raise exception 'not_signed_in' using errcode = '42501'; end if;
  select * into inv from private.invites
    where code = upper(regexp_replace(invite_code, '[^A-Za-z0-9]', '', 'g')) and expires_at > now()
    for update;
  if not found then raise exception 'invalid_code'; end if;
  if private.my_role(inv.household_id) is not null then return inv.household_id; end if;

  -- Coming back revives the old member, so past expenses still point at the same person.
  insert into public.members (household_id, user_id, name, role, color)
  values (inv.household_id, auth.uid(), btrim(my_name), inv.role,
          (select count(*) % 6 from public.members where household_id = inv.household_id))
  on conflict (household_id, user_id) do update set name = excluded.name, role = excluded.role, deleted_at = null;
  delete from private.invites where code = inv.code;
  return inv.household_id;
end $$;

-- Locks the household so two admins can't leave at the same moment.
create function private.member_for_change(target uuid) returns public.members
language plpgsql security definer set search_path = '' as $$
declare m public.members;
begin
  select * into m from public.members where id = target and deleted_at is null;
  if not found or private.my_role(m.household_id) is null then raise exception 'not_found'; end if;
  perform 1 from public.households where id = m.household_id for update;
  select * into m from public.members where id = target and deleted_at is null;
  if not found then raise exception 'not_found'; end if;
  return m;
end $$;

create function private.is_last_admin(m public.members) returns boolean
language sql security definer set search_path = '' as $$
  select m.role = 'admin' and not exists (
    select 1 from public.members o
    where o.household_id = m.household_id and o.id <> m.id and o.role = 'admin' and o.deleted_at is null)
$$;

-- Leave, or remove someone as an admin. The last person out deletes the household.
create function public.remove_member(member uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.members := private.member_for_change(member);
begin
  if m.user_id is distinct from auth.uid() and private.my_role(m.household_id) <> 'admin' then
    raise exception 'admins_only' using errcode = '42501';
  end if;
  if not exists (select 1 from public.members where household_id = m.household_id and id <> m.id and deleted_at is null) then
    delete from public.households where id = m.household_id;
    return;
  end if;
  if private.is_last_admin(m) then raise exception 'last_admin'; end if;
  update public.members set deleted_at = now() where id = m.id;
end $$;

create function public.set_member_role(member uuid, new_role public.member_role) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.members := private.member_for_change(member);
begin
  if private.my_role(m.household_id) <> 'admin' then raise exception 'admins_only' using errcode = '42501'; end if;
  if new_role <> 'admin' and private.is_last_admin(m) then raise exception 'last_admin'; end if;
  update public.members set role = new_role where id = m.id;
end $$;

revoke execute on all functions in schema public, private from public, anon, authenticated;
grant execute on function private.my_role(uuid) to authenticated;
grant execute on function public.create_household(text, text), public.create_invite(uuid, public.member_role),
  public.join_household(text, text), public.remove_member(uuid), public.set_member_role(uuid, public.member_role) to authenticated;

-- A phone only needs to hear "this household moved on"; it then pulls what changed.
alter publication supabase_realtime add table public.households;
