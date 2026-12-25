begin;
select plan(20);
-- a: admin, b: adult, c: child, d: view only, e: stranger
insert into auth.users (id, email) select ('00000000-0000-0000-0000-00000000000' || u)::uuid, u || '@bayti.test' from unnest(array['a','b','c','d','e']) u;
create temp table t (k text primary key, v text); grant all on t to authenticated;
create function pg_temp.act_as(u text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-00000000000' || u, 'role', 'authenticated')::text, true),
         set_config('role', 'authenticated', true) $$;
create function pg_temp.h() returns uuid language sql as $$ select v::uuid from t where k = 'h' $$;
create function pg_temp.file(n int) returns text language sql as $$ select pg_temp.h() || '/40000000-0000-0000-0000-00000000000' || n || '.pdf' $$;
create function pg_temp.sees() returns text language sql as $$ select coalesce(string_agg(title, ',' order by title), '') from public.documents $$;
create function pg_temp.files() returns int language sql as $$ select count(*)::int from storage.objects where bucket_id = 'documents' $$;

select pg_temp.act_as('a');
insert into t select 'h', public.create_household('Home', 'Ana');
insert into t select r, (public.create_invite(pg_temp.h(), r::public.member_role)).code from unnest(array['adult','child','viewer']) r;
select pg_temp.act_as('b'); insert into t select 'b', public.join_household((select v from t where k='adult'), 'Ben');
select pg_temp.act_as('c'); insert into t select 'c', public.join_household((select v from t where k='child'), 'Kid');
select pg_temp.act_as('d'); insert into t select 'd', public.join_household((select v from t where k='viewer'), 'Nan');

select pg_temp.act_as('b');
insert into storage.objects (bucket_id, name, owner_id) select 'documents', pg_temp.file(n), '00000000-0000-0000-0000-00000000000b' from generate_series(1, 4) n;
select is(pg_temp.files(), 4, 'the uploader sees files that have no document yet');
select pg_temp.act_as('a');
select is(pg_temp.files(), 0, 'nobody else does');
select pg_temp.act_as('b');
insert into public.documents (id, household_id, title, category, audience, viewers) values
  ('40000000-0000-0000-0000-000000000001', pg_temp.h(), '1 all', 'other', 'everyone', '{}'),
  ('40000000-0000-0000-0000-000000000003', pg_temp.h(), '3 kid', 'other', 'chosen', array[(select id from public.members where name = 'Kid')]),
  ('40000000-0000-0000-0000-000000000004', pg_temp.h(), '4 me', 'other', 'chosen', '{}');
insert into public.documents (id, household_id, title, category, added_by) values
  ('40000000-0000-0000-0000-000000000002', pg_temp.h(), '2 adults', 'other', (select id from public.members where name = 'Ana'));
select is(pg_temp.sees(), '1 all,2 adults,3 kid,4 me', 'whoever added a document opens it');
select is(pg_temp.files(), 4, 'and its file');
select is((select count(*)::int from public.documents d join public.members m on m.id = d.added_by where m.name = 'Ben'), 4, 'nobody can add in someone else''s name');

select pg_temp.act_as('a');
select is(pg_temp.sees(), '1 all,2 adults', 'an admin sees no private documents; grown-ups only is the default');
select is(pg_temp.files(), 2, 'nor their files');
update public.documents set audience = 'everyone', added_by = (select id from public.members where name = 'Ana'), title = '2 renamed' where title = '2 adults';
select is((select title || ' ' || audience from public.documents where title like '2%'), '2 renamed adults', 'another adult may rename, but not change who can open it');
select set_config('storage.allow_delete_query', 'true', true);
delete from storage.objects where name = pg_temp.file(4);
select throws_ok($$insert into public.documents (id, household_id, title, category, audience) values ('40000000-0000-0000-0000-000000000004', pg_temp.h(), 'Mine now', 'other', 'everyone')
  on conflict (id) do update set title = excluded.title, audience = excluded.audience$$, '42501', null, 'a private document cannot be taken over by its id');

select pg_temp.act_as('c');
select is(pg_temp.sees(), '1 all,3 kid', 'a child sees what is for everyone or for them');
select is(pg_temp.files(), 2, 'and only those files');
update public.documents set audience = 'everyone', title = 'x';
select is(pg_temp.sees(), '1 all,3 kid', 'and changes nothing');
select pg_temp.act_as('d'); select is(pg_temp.sees(), '1 all', 'view only sees what is for everyone');
select pg_temp.act_as('e'); select is(pg_temp.sees() || pg_temp.files(), '0', 'a stranger sees nothing');

select pg_temp.act_as('b');
select is(pg_temp.files(), 4, 'an admin could not delete a private file');
update public.documents set audience = 'chosen' where title = '1 all';
select pg_temp.act_as('c');
select is(pg_temp.sees() || pg_temp.files(), '3 kid1', 'restricting a document takes it away');

-- The person who added them leaves
select pg_temp.act_as('b'); select public.remove_member((select id from public.members where name = 'Ben'));
select is(pg_temp.sees() || pg_temp.files(), '0', 'leaving ends access, even to your own');
select pg_temp.act_as('a');
select is(pg_temp.sees(), '2 renamed', 'and private documents stay private');
update public.documents set audience = 'everyone';
select pg_temp.act_as('c');
select is(pg_temp.sees(), '2 renamed,3 kid', 'an admin takes over the documents they could already open');
reset role;
select is(private.my_role_for_file('x/../y'), null, 'odd paths belong to nobody');
select * from finish();
rollback;
