-- SPANTHER: account roles (Aziz, 2026-11-29). user: the game as sold; tester: developers and testers, the whole game
-- on any phone they sign in on without the subscription; admin: the same, and the right to change roles and premium
-- (set_role, set_premium; every change goes into admin_log). Who bought the subscription only Apple knows (StoreKit
-- on the phone, Family Sharing): this database has no purchases.

alter table public.accounts drop constraint if exists accounts_role_check;
alter table public.accounts add constraint accounts_role_check check (role in ('user', 'tester', 'admin'));

-- Whoever signed up before the first migration ran has no account row (the sign-up trigger was not there yet), so the
-- app could not sync for them: they get theirs now, with the sign-in email.
insert into public.accounts (id, email)
    select u.id, u.email from auth.users u
    on conflict (id) do nothing;
