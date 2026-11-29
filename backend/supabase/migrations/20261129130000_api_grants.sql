-- SPANTHER: what the app's signed-in role may do on each table, granted by name. Supabase projects made since 2025
-- (ours too) no longer give the API roles select, insert, update and delete on new tables, so without these every
-- call of the app got 403 «permission denied» and the app said «Не удалось синхронизировать» (found 2026-11-29 in
-- the API logs). Row level security still decides which rows; the earlier migrations' revokes still hold.

-- Accounts: read the own row (admins every row); change only the language.
grant select on public.accounts to authenticated;
grant update (language) on public.accounts to authenticated;
-- Players: read, add and update (the merge trigger keeps the newer change); never delete, a player is marked deleted.
grant select, insert, update on public.profiles to authenticated;
-- Plays: read and add only.
grant select, insert on public.plays to authenticated;
-- Admin log and AI reports: read (admins the log, everyone their own reports); rows come from functions only.
grant select on public.admin_log, public.ai_reports to authenticated;

-- The server's own key (never in the app) for later server functions: it bypasses row level security anyway.
grant select, insert, update, delete on public.accounts, public.profiles, public.plays, public.admin_log,
    public.ai_reports to service_role;
