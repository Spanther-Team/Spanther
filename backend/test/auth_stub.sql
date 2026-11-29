-- What every Supabase project has, cut to what the migration uses: the API roles, auth.users and auth.uid().
-- Only for test/run.sh: on Supabase these come with the project.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create role supabase_auth_admin nologin;

create schema auth;
create table auth.users (id uuid primary key, email text);
create function auth.uid() returns uuid language sql stable as $$
    select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
grant usage on schema auth to anon, authenticated, supabase_auth_admin;
grant execute on function auth.uid() to anon, authenticated;
grant select, insert, update, delete on auth.users to supabase_auth_admin;

-- Projects made since 2025 (ours, hmwcfvfnngexdfzwzmtq, checked 2026-11-29) give the API roles no select, insert,
-- update or delete on new tables in public: each migration grants what the app needs by name
-- (20261129130000_api_grants.sql). Functions stay executable by everyone unless a migration revokes it.
grant usage on schema public to anon, authenticated, service_role;
alter default privileges in schema public grant references, trigger, truncate on tables to anon, authenticated, service_role;
