begin;
select plan(18);
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'a@bayti.test'), ('00000000-0000-0000-0000-00000000000b', 'b@bayti.test'),
  ('00000000-0000-0000-0000-00000000000c', 'c@bayti.test');
create temp table t (k text primary key, v text); grant all on t to authenticated;
create function pg_temp.act_as(u text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-00000000000' || u, 'role', 'authenticated')::text, true),
         set_config('role', 'authenticated', true) $$;
create function pg_temp.path(k text) returns text language sql as $$ select (select v from t where t.k = path.k) || '/40000000-0000-0000-0000-000000000001.pdf' $$;

select pg_temp.act_as('c');
insert into t select 'h2', public.create_household('Other', 'Cat');
insert into public.bills (id, household_id, name, amount_cents, due_on) values ('30000000-0000-0000-0000-000000000002', (select v from t where k='h2')::uuid, 'Theirs', 1, '2027-01-01');
select pg_temp.act_as('a');
insert into t select 'h', public.create_household('Home', 'Ana');
insert into t select 'child', code from public.create_invite((select v from t where k='h')::uuid, 'child');
select pg_temp.act_as('b');
select public.join_household((select v from t where k='child'), 'Kid');

-- Grown-up
select pg_temp.act_as('a');
select lives_ok($$insert into storage.objects (bucket_id, name, owner_id) values ('documents', pg_temp.path('h'), '00000000-0000-0000-0000-00000000000a')$$, 'an adult adds a file');
select lives_ok($$insert into public.documents (id, household_id, title, category, audience) values ('40000000-0000-0000-0000-000000000001', (select v from t where k='h')::uuid, 'Lease', 'home', 'everyone')$$, 'an adult adds a document');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('documents', pg_temp.path('h2'))$$, '42501', null, 'not into another household');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('documents', (select v from t where k='h') || '/../x.pdf')$$, '42501', null, 'only at the expected path');
select throws_ok($$update public.documents set bill_id = '30000000-0000-0000-0000-000000000002'$$, '23503', null, 'a linked bill must be from the same household');
update storage.objects set name = 'moved' where bucket_id = 'documents';
select isnt_empty($$select 1 from storage.objects where name = pg_temp.path('h')$$, 'a file cannot be moved or replaced');

-- Child
select pg_temp.act_as('b');
select isnt_empty($$select 1 from storage.objects where bucket_id = 'documents'$$, 'a child can open a file for everyone');
select isnt_empty('select 1 from public.documents', 'a child sees documents for everyone');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('documents', replace(pg_temp.path('h'), '01.pdf', '02.pdf'))$$, '42501', null, 'a child cannot add files');
select throws_ok($$insert into public.documents (id, household_id, title, category) values (gen_random_uuid(), (select v from t where k='h')::uuid, 'x', 'home')$$, '42501', null, 'a child cannot add documents');
select lives_ok($$insert into public.notes (id, household_id, content, edited_at) values ('50000000-0000-0000-0000-000000000001', (select v from t where k='h')::uuid, 'Wifi', now())$$, 'a child can write notes');

-- Stranger
select pg_temp.act_as('c');
select is_empty($$select 1 from storage.objects where bucket_id = 'documents'$$, 'a stranger sees no files');
select is_empty('select 1 from public.documents', 'a stranger sees no documents');
select is_empty('select 1 from public.notes', 'a stranger sees no notes');

-- Calendar and tasks
select pg_temp.act_as('a');
select lives_ok($$insert into public.events (id, household_id, title, starts_at, ends_at, repeats, skips) values (gen_random_uuid(), (select v from t where k='h')::uuid, 'Swim', '2027-01-01 10:00Z', '2027-01-01 11:00Z', 'biweekly', '{2027-01-15}')$$, 'an event repeats and skips a day');
select throws_ok($$update public.events set ends_at = '2026-01-01'$$, '23514', null, 'an event cannot end before it starts');
select lives_ok($$insert into public.chores (id, household_id, title) values ('60000000-0000-0000-0000-000000000001', (select v from t where k='h')::uuid, 'Fix shelf')$$, 'a task needs no date');
select throws_ok($$update public.chores set repeats = 'weekly'$$, '23514', null, 'unless it repeats');
select * from finish();
rollback;
