-- Keep the old JSON shape readable while eliminating terminal credentials from discovery.
alter table public.omux_account_devices
    drop constraint omux_account_devices_pairing_links_check,
    alter column pairing_links set default '{}'::text[];

update public.omux_account_devices set pairing_links = '{}'::text[];

alter table public.omux_account_devices
    add constraint omux_account_devices_presence_only check (cardinality(pairing_links) = 0);

-- Enforce ownership at the database boundary, including for older function deployments.
create function public.omux_preserve_push_owner() returns trigger
language plpgsql set search_path = ''
as $$
begin
    if new.owner_id is distinct from old.owner_id then
        raise exception 'Push registration owner is immutable' using errcode = '23514';
    end if;
    return new;
end;
$$;

create trigger omux_preserve_push_owner before update on public.omux_push_registrations
for each row execute function public.omux_preserve_push_owner();
revoke all on function public.omux_preserve_push_owner() from public, anon, authenticated;

create function public.omux_register_push(p_owner uuid, p_token text) returns boolean
language plpgsql set search_path = ''
as $$
begin
    insert into public.omux_push_registrations as registration (token, owner_id)
    values (p_token, p_owner)
    on conflict (token) do update set updated_at = now()
    where registration.owner_id = excluded.owner_id;
    return found;
end;
$$;

revoke all on function public.omux_register_push(uuid, text) from public, anon, authenticated;
grant execute on function public.omux_register_push(uuid, text) to service_role;
