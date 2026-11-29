-- The parent's report in words (functions/parent-report). The app sends a player's last 7 days as numbers only, the
-- function asks the AI to word them. This table keeps one row per AI report taken, to hold each account to a few a
-- day: only the account and the time, never the numbers or the text.

create table public.ai_reports (
    id          bigint generated always as identity primary key,
    account_id  uuid not null default auth.uid() references public.accounts (id) on delete cascade,
    created_at  timestamptz not null default now()
);

create index ai_reports_by_account on public.ai_reports (account_id, created_at);

alter table public.ai_reports enable row level security;

create policy "ai_reports: owner reads" on public.ai_reports
    for select to authenticated using (account_id = auth.uid());
revoke insert, update, delete on public.ai_reports from anon, authenticated;
revoke all on public.ai_reports from anon;

-- Takes one of the day's AI reports for the signed-in account: true while fewer than per_day (at most 20) were taken
-- in the last 24 hours, and the report is counted; false once they are used up. Two calls of one account wait for
-- each other on the account's row, so a burst cannot take more.
create function public.take_ai_report(per_day integer default 5) returns boolean
    language plpgsql security definer set search_path = public as $$
declare
    me uuid := auth.uid();
    taken integer;
begin
    if me is null then
        raise exception 'not signed in' using errcode = '42501';
    end if;
    perform 1 from public.accounts where id = me for update;
    if not found then
        raise exception 'no account' using errcode = '42501';
    end if;
    select count(*) into taken from public.ai_reports
        where account_id = me and created_at > now() - interval '24 hours';
    if taken >= least(greatest(coalesce(per_day, 5), 1), 20) then
        return false;
    end if;
    insert into public.ai_reports (account_id) values (me);
    return true;
end $$;

revoke execute on function public.take_ai_report(integer) from public, anon;
grant execute on function public.take_ai_report(integer) to authenticated;
