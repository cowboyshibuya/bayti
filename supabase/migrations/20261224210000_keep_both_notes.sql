-- For most things the last edit wins. A page of writing is worth more than that:
-- an edit made without seeing someone else's latest text keeps both.
alter table public.notes add column seen_at timestamptz; -- edited_at of the last version by someone else that this text builds on

create function private.keep_both_notes() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.content = old.content or old.deleted_at is not null then return new; end if;
  if new.edited_by is not distinct from old.edited_by then
    -- An older copy coming back, for example pinned or deleted while offline: the newer text stays.
    if new.edited_at < old.edited_at then
      new.content := old.content; new.edited_at := old.edited_at; new.seen_at := old.seen_at; new.deleted_at := null;
    end if;
  elsif new.seen_at is null or abs(extract(epoch from new.seen_at - old.edited_at)) > 0.002 then
    insert into public.notes (id, household_id, content, pinned, edited_at, edited_by, seen_at)
    values (gen_random_uuid(), old.household_id, old.content, old.pinned, old.edited_at, old.edited_by, old.seen_at);
  end if;
  return new;
end $$;
revoke execute on function private.keep_both_notes() from public, anon, authenticated;
create trigger keep_both before update on public.notes for each row execute function private.keep_both_notes();
