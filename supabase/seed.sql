-- The default account for trying Bayti on the local server, with a home that has something in it.
-- Loaded by `supabase db reset`, or by hand; running it again changes nothing. Never used on the hosted project.
-- Sign in: test@bayti.test / bayti-local-test (also "Use the test account" in debug builds).
do $$
declare u uuid := '7e570000-0000-4000-8000-000000000001'; h uuid; me uuid; sam uuid;
begin
  if exists (select 1 from auth.users where email = 'test@bayti.test') then return; end if;
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
                          created_at, updated_at, confirmation_token, recovery_token, email_change, email_change_token_new)
  values ('00000000-0000-0000-0000-000000000000', u, 'authenticated', 'authenticated', 'test@bayti.test',
          extensions.crypt('bayti-local-test', extensions.gen_salt('bf')), now(), '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', '');
  insert into auth.identities (id, user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), u, u::text, 'email', jsonb_build_object('sub', u, 'email', 'test@bayti.test', 'email_verified', true), now(), now(), now());

  insert into public.households (name, budget_cents) values ('Test home', 150000) returning id into h;
  insert into public.members (household_id, user_id, name, role) values (h, u, 'Alex', 'admin') returning id into me;
  insert into public.members (household_id, name, role, color) values (h, 'Sam', 'adult', 1) returning id into sam;
  insert into public.members (household_id, name, role, color) values (h, 'Noa', 'child', 2);
  insert into public.expenses (id, household_id, amount_cents, category, note, spent_on, paid_by) values
    (gen_random_uuid(), h, 6420, 'groceries', 'Market', current_date, me), (gen_random_uuid(), h, 2850, 'transport', 'Train', current_date, sam);
  insert into public.bills (id, household_id, name, amount_cents, due_on, repeats, repeat_day) values
    (gen_random_uuid(), h, 'Electricity', 9420, current_date + 3, 'monthly', extract(day from current_date + 3));
  insert into public.events (id, household_id, title, starts_at, member_id) values (gen_random_uuid(), h, 'Dentist', date_trunc('day', now()) + interval '1 day 14 hours', me);
  insert into public.chores (id, household_id, title, due_on) values (gen_random_uuid(), h, 'Take out the bins', current_date);
  insert into public.shopping_items (id, household_id, name) select gen_random_uuid(), h, n from unnest(array['Milk', 'Bread', 'Apples']) n;
end $$;
