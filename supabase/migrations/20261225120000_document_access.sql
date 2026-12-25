-- Each document says who may open it: everyone at home, the grown-ups, or only the people chosen.
-- Whoever added it can always open it, and is the one who decides. Admins get no special view:
-- a private document is private.
alter table public.documents
  add column audience text not null default 'adults' check (audience in ('everyone', 'adults', 'chosen')),
  add column viewers uuid[] not null default '{}' check (cardinality(viewers) <= 50); -- members, for 'chosen'

create function private.can_open(household uuid, audience text, viewers uuid[], added_by uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.members m
    where m.household_id = household and m.user_id = (select auth.uid()) and m.deleted_at is null
      and (m.id = can_open.added_by
        or can_open.audience = 'everyone'
        or (can_open.audience = 'adults' and m.role in ('admin', 'adult'))
        or (can_open.audience = 'chosen' and m.id = any (can_open.viewers))))
$$;

-- The server fills in who added it, and only that person changes who may open it. Once they have left,
-- an admin who can open it takes over. Anyone else's edit keeps the access as it was, so an old copy
-- edited offline can't undo a restriction.
create function private.guard_document() returns trigger
language plpgsql security definer set search_path = '' as $$
declare me uuid;
begin
  if auth.uid() is null then return new; end if; -- maintenance, not a phone
  select id into me from public.members where household_id = new.household_id and user_id = auth.uid() and deleted_at is null;
  if tg_op = 'INSERT' then
    new.added_by := me;
  else
    new.added_by := old.added_by;
    if old.added_by is distinct from me and not (
      private.my_role(old.household_id) = 'admin'
      and not exists (select 1 from public.members where id = old.added_by and deleted_at is null)
    ) then
      new.audience := old.audience;
      new.viewers := old.viewers;
    end if;
  end if;
  return new;
end $$;
create trigger guard before insert or update on public.documents for each row execute function private.guard_document();

drop policy read on public.documents;
drop policy change on public.documents;
create policy read on public.documents for select to authenticated
  using (private.can_open(household_id, audience, viewers, added_by));
create policy change on public.documents for update to authenticated
  using (private.my_role(household_id) in ('admin', 'adult') and private.can_open(household_id, audience, viewers, added_by));

-- A file follows its document. It's uploaded first, so until the document exists only the uploader sees it.
create function private.can_open_file(path text, uploader text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare d public.documents;
begin
  if private.my_role_for_file(path) is null then return false; end if;
  select * into d from public.documents where id = left(split_part(path, '/', 2), 36)::uuid;
  if not found then return uploader = auth.uid()::text; end if;
  return d.household_id = split_part(path, '/', 1)::uuid and private.can_open(d.household_id, d.audience, d.viewers, d.added_by);
end $$;

drop policy "documents: read" on storage.objects;
drop policy "documents: remove" on storage.objects;
create policy "documents: read" on storage.objects for select to authenticated
  using (bucket_id = 'documents' and private.can_open_file(name, owner_id));
create policy "documents: remove" on storage.objects for delete to authenticated
  using (bucket_id = 'documents' and private.my_role_for_file(name) in ('admin', 'adult') and private.can_open_file(name, owner_id));

revoke execute on function private.can_open(uuid, text, uuid[], uuid), private.can_open_file(text, text), private.guard_document()
  from public, anon, authenticated;
grant execute on function private.can_open(uuid, text, uuid[], uuid), private.can_open_file(text, text) to authenticated;
