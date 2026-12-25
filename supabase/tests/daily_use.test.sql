begin;
select plan(5);
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000a', 'a@bayti.test'), ('00000000-0000-0000-0000-00000000000b', 'b@bayti.test');
create temp table t (k text primary key, v uuid); grant all on t to authenticated;
create function pg_temp.act_as(u text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-00000000000' || u, 'role', 'authenticated')::text, true),
         set_config('role', 'authenticated', true) $$;
select pg_temp.act_as('b');
insert into t select 'h2', public.create_household('Other', 'Ben');
insert into t select 'mb', id from public.members;
select pg_temp.act_as('a');
insert into t select 'h', public.create_household('Home', 'Ana');
insert into t select 'ma', id from public.members;

select lives_ok($$insert into public.bills (id, household_id, name, amount_cents, due_on, repeats, repeat_day)
  values ('30000000-0000-0000-0000-000000000001', (select v from t where k='h'), 'Rent', 90000, '2027-01-31', 'monthly', 31)$$, 'a bill can repeat');
select lives_ok($$update public.bills set paid_at = now(), paid_by = (select v from t where k='ma')$$, 'a member can be the payer');
select throws_ok($$update public.bills set paid_by = (select v from t where k='mb')$$, '23503', null, 'the payer must belong to the household');
select throws_ok($$update public.bills set repeats = 'hourly'$$, '23514', null, 'unknown repeats are refused');
select throws_ok($$update public.bills set repeat_day = 32$$, '23514', null, 'the repeat day must exist');
select * from finish();
rollback;
