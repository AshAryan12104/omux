-- Account-scoped discovery. Terminal traffic travels directly between devices.
create table public.omux_account_devices (
    id uuid not null,
    owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
    name text not null check (char_length(name) between 1 and 120),
    pairing_links text[] not null check (cardinality(pairing_links) between 1 and 8),
    seen_at timestamptz not null default now(),
    primary key (owner_id, id)
);

create index omux_account_devices_owner_seen_idx
    on public.omux_account_devices (owner_id, seen_at desc);

create function public.omux_touch_account_device() returns trigger
language plpgsql set search_path = ''
as $$
begin
    new.seen_at := now();
    return new;
end;
$$;

create trigger omux_touch_device before insert or update on public.omux_account_devices
for each row execute function public.omux_touch_account_device();

alter table public.omux_account_devices enable row level security;
revoke all on public.omux_account_devices from public, anon, authenticated;
grant select, insert, update, delete on public.omux_account_devices to authenticated;

create policy omux_account_devices_select on public.omux_account_devices
    for select to authenticated using (owner_id = (select auth.uid()));
create policy omux_account_devices_insert on public.omux_account_devices
    for insert to authenticated with check (owner_id = (select auth.uid()));
create policy omux_account_devices_update on public.omux_account_devices
    for update to authenticated using (owner_id = (select auth.uid()))
    with check (owner_id = (select auth.uid()));
create policy omux_account_devices_delete on public.omux_account_devices
    for delete to authenticated using (owner_id = (select auth.uid()));
