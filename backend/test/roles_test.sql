-- Account roles (20261129120000_roles.sql). Run by test/run.sh after ai_reports_test.sql.

\set E '''e0000000-0000-4000-8000-000000000005'''
\set F '''e0000000-0000-4000-8000-000000000006'''

set role supabase_auth_admin;
insert into auth.users (id, email) values (:E, 'e@test'), (:F, 'f@test');
reset role;
-- The first admin is made by hand in the SQL Editor (backend/README.md).
update public.accounts set role = 'admin' where id = :E;

set role authenticated;
set request.jwt.claim.sub = 'e0000000-0000-4000-8000-000000000005';
do $$ begin
    perform public.set_role('e0000000-0000-4000-8000-000000000006', 'tester');
    assert (select role from public.accounts where id = 'e0000000-0000-4000-8000-000000000006') = 'tester',
           'an admin makes a tester';
    begin
        perform public.set_role('e0000000-0000-4000-8000-000000000006', 'owner');
        raise exception 'a role outside user, tester and admin went in';
    exception when check_violation then null;
    end;
end $$;

set request.jwt.claim.sub = 'e0000000-0000-4000-8000-000000000006';
do $$ begin
    assert (select role from public.accounts where id = auth.uid()) = 'tester', 'the tester reads their own role';
    begin
        perform public.set_role('e0000000-0000-4000-8000-000000000006', 'admin');
        raise exception 'a tester made themselves admin';
    exception when insufficient_privilege then null;
    end;
    begin
        update public.accounts set role = 'admin' where id = auth.uid();
        raise exception 'a tester changed their role by hand';
    exception when insufficient_privilege then null;
    end;
end $$;

reset role;
do $$ begin
    assert (select count(*) from public.admin_log where target_id = 'e0000000-0000-4000-8000-000000000006') >= 1,
           'the new tester is in the admin log';
end $$;

-- A sign-up from before the migrations (test/run.sh adds it before them): the roles migration gave it its account.
do $$ begin
    assert (select email from public.accounts where id = 'e0000000-0000-4000-8000-000000000007') = 'g@test',
           'the backfill gives the early sign-up its account with the email';
end $$;

\echo 'role checks passed'
