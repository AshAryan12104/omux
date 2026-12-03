-- Minimal Supabase Auth objects used by the migrations and RLS tests.
create role anon;
create role authenticated;
create role service_role bypassrls;
create schema auth;
create table auth.users (id uuid primary key);

create function auth.uid() returns uuid
language sql stable
set search_path = ''
as $$
    select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;

grant usage on schema auth to anon, authenticated, service_role;
