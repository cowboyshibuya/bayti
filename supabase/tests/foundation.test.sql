begin;
select plan(32);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'a@bayti.test'), ('00000000-0000-0000-0000-00000000000b', 'b@bayti.test'),
  ('00000000-0000-0000-0000-00000000000c', 'c@bayti.test'), ('00000000-0000-0000-0000-00000000000d', 'd@bayti.test');
create function pg_temp.act_as(u text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-00000000000' || u, 'role', 'authenticated')::text, true),
         set_config('role', 'authenticated', true) $$;
create temp table t (k text primary key, v text); grant all on t to authenticated;

-- Household and invites
select pg_temp.act_as('a');
insert into t select 'h', public.create_household(' Home ', 'Ana');
select is((select name from public.households), 'Home', 'creator sees the household, name trimmed');
select is((select role::text from public.members), 'admin', 'creator is admin');
insert into t select 'adult', code from public.create_invite((select v from t where k='h')::uuid, 'adult');
insert into t select 'child', code from public.create_invite((select v from t where k='h')::uuid, 'child');
select matches((select v from t where k='adult'), '^[A-Z2-9]{8}$', 'code is 8 readable characters');
insert into t select 'ma', id::text from public.members;

select pg_temp.act_as('b');
select is_empty('select 1 from public.households', 'a stranger sees no household');
select is_empty('select 1 from public.members', 'a stranger sees no members');
select throws_ok($$select public.join_household('AAAAAAAA', 'Ben')$$, 'invalid_code');
select throws_ok(format($$select * from public.create_invite(%L, 'admin')$$, (select v from t where k='h')), 'admins_only');
select lives_ok(format($$select public.join_household(%L, 'Ben')$$, lower(substr((select v from t where k='adult'),1,4)) || '-' || lower(substr((select v from t where k='adult'),5))), 'code works lower case with a dash');
insert into t select 'mb', id::text from public.members where name='Ben';
select throws_ok(format($$select * from public.create_invite(%L, 'admin')$$, (select v from t where k='h')), 'admins_only', 'an adult cannot invite');
select throws_ok(format($$select public.set_member_role(%L, 'admin')$$, (select v from t where k='mb')), 'admins_only', 'an adult cannot promote themself');
select throws_ok($$update public.members set role='admin'$$, '42501', null, 'members cannot be edited directly');

select pg_temp.act_as('c');
select throws_ok(format($$select public.join_household(%L, 'Cat')$$, (select v from t where k='adult')), 'invalid_code', 'a code works once');
select lives_ok(format($$select public.join_household(%L, 'Cat')$$, (select v from t where k='child')), 'child joins');

-- Who can write what
select throws_ok(format($$insert into public.expenses (id, household_id, amount_cents, category, spent_on, paid_by) values (gen_random_uuid(), %L, 100, 'home', '2026-01-01', %L)$$, (select v from t where k='h'), (select v from t where k='ma')), '42501', null, 'a child cannot add an expense');
select lives_ok(format($$insert into public.shopping_items (id, household_id, name) values ('10000000-0000-0000-0000-000000000001', %L, 'Milk')$$, (select v from t where k='h')), 'a child can add shopping');
select pg_temp.act_as('b');
select lives_ok(format($$insert into public.expenses (id, household_id, amount_cents, category, spent_on, paid_by) values ('20000000-0000-0000-0000-000000000001', %L, 100, 'home', '2026-01-01', %L)$$, (select v from t where k='h'), (select v from t where k='ma')), 'an adult can add an expense');
select throws_ok($$delete from public.expenses$$, '42501', null, 'nobody hard deletes');
select pg_temp.act_as('d');
select is_empty('select 1 from public.expenses', 'a stranger sees no expenses');
select throws_ok(format($$insert into public.shopping_items (id, household_id, name) values (gen_random_uuid(), %L, 'x')$$, (select v from t where k='h')), '42501', null, 'a stranger cannot add');
insert into t select 'h2', public.create_household('Other', 'Dan');
insert into t select 'md', id::text from public.members;
select throws_ok(format($$insert into public.shopping_items (id, household_id, name) values ('10000000-0000-0000-0000-000000000001', %L, 'steal') on conflict (id) do update set name = excluded.name$$, (select v from t where k='h2')), '42501', null, 'a known id cannot be used to overwrite another household');
select throws_ok(format($$insert into public.expenses (id, household_id, amount_cents, category, spent_on, paid_by) values (gen_random_uuid(), %L, 100, 'home', '2026-01-01', %L)$$, (select v from t where k='h2'), (select v from t where k='ma')), '23503', null, 'payer must belong to the same household');

-- Revisions
select pg_temp.act_as('a');
select is((select rev from public.households), (select max(rev) from (select rev from public.members union all select rev from public.expenses union all select rev from public.shopping_items) r), 'household rev is the latest row rev');
insert into t select 'rev', rev::text from public.households;
update public.shopping_items set done_at = now();
select cmp_ok((select rev from public.shopping_items), '>', (select v from t where k='rev')::bigint, 'an edit moves the row forward');
update public.households set budget_cents = 240000;
select cmp_ok((select rev from public.households), '>', (select rev from public.shopping_items), 'a budget change moves the household forward');
select throws_ok($$update public.households set rev = 0$$, '42501', null, 'rev cannot be set by hand');

-- Leaving
select throws_ok(format($$select public.remove_member(%L)$$, (select v from t where k='ma')), 'last_admin', 'the last admin cannot leave others behind');
select throws_ok(format($$select public.set_member_role(%L, 'adult')$$, (select v from t where k='ma')), 'last_admin', 'the last admin cannot step down');
select lives_ok(format($$select public.remove_member(%L)$$, (select v from t where k='mb')), 'an admin removes a member');
select pg_temp.act_as('b');
select is_empty('select 1 from public.expenses', 'a removed member loses access');
select pg_temp.act_as('c');
select throws_ok(format($$select public.remove_member(%L)$$, (select v from t where k='ma')), 'admins_only', 'a child cannot remove anyone');
select pg_temp.act_as('d');
select lives_ok(format($$select public.remove_member(%L)$$, (select v from t where k='md')), 'the last person can leave');
reset role;
select is_empty(format($$select 1 from public.households where id = %L$$, (select v from t where k='h2')), 'and the empty household is gone');
select * from finish();
rollback;
