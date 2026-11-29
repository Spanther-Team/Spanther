-- The AI reports' daily limit (20261129090000_parent_report.sql). Run by test/run.sh after rls_test.sql.

\set C '''d0000000-0000-4000-8000-000000000003'''
\set D '''d0000000-0000-4000-8000-000000000004'''

set role supabase_auth_admin;
insert into auth.users (id, email) values (:C, 'c@test'), (:D, 'd@test');
reset role;

set role authenticated;
set request.jwt.claim.sub = 'd0000000-0000-4000-8000-000000000003';
do $$ begin
    assert public.take_ai_report(2), 'the first report of the day is taken';
    assert public.take_ai_report(2), 'the second too';
    assert not public.take_ai_report(2), 'the third is over the limit of two';
    assert (select count(*) from public.ai_reports) = 2, 'C sees the two taken';
    begin
        insert into public.ai_reports (account_id) values ('d0000000-0000-4000-8000-000000000003');
        raise exception 'C added a report row past the function';
    exception when insufficient_privilege then null;
    end;
end $$;

set request.jwt.claim.sub = 'd0000000-0000-4000-8000-000000000004';
do $$ begin
    assert (select count(*) from public.ai_reports) = 0, 'D does not see the reports of C';
    assert public.take_ai_report(500), 'D has its own limit';
    assert (select count(*) from public.ai_reports) = 1, 'D sees its one';
end $$;

set role anon;
set request.jwt.claim.sub = '';
do $$ begin
    begin
        perform public.take_ai_report(5);
        raise exception 'anon took a report';
    exception when insufficient_privilege then null;
    end;
end $$;

reset role;
set role supabase_auth_admin;
delete from auth.users where id = :C;
reset role;
do $$ begin
    assert (select count(*) from public.ai_reports where account_id = 'd0000000-0000-4000-8000-000000000003') = 0,
           'a deleted account takes its report rows';
end $$;

\echo 'ai report checks passed'
