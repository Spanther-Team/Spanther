-- SPANTHER: the functions the API may call, by name (Supabase security advisor, 2026-11-29). Trigger functions are
-- not for calling over /rest/v1/rpc: nobody gets EXECUTE on them (a trigger fires without it). is_admin is for row
-- level security of signed-in users only. set_role, set_premium, delete_my_account and take_ai_report stay callable
-- by signed-in users on purpose: each checks who calls inside.

revoke execute on function public.handle_new_user(), public.handle_user_email(), public.accounts_log(),
    public.profiles_merge(), public.profiles_stamp() from public, anon, authenticated;
revoke execute on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated;
