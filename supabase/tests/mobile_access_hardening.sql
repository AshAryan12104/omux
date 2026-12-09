begin;

insert into auth.users (id) values
    ('10000000-0000-0000-0000-000000000001'),
    ('10000000-0000-0000-0000-000000000002');

set local role service_role;
do $$
declare
    first_owner uuid := '10000000-0000-0000-0000-000000000001';
    second_owner uuid := '10000000-0000-0000-0000-000000000002';
    fixture text := 'synthetic-notification-token';
begin
    if not public.omux_register_push(first_owner, fixture) then
        raise exception 'Initial push registration failed';
    end if;
    if not public.omux_register_push(first_owner, fixture) then
        raise exception 'An existing owner could not renew their registration';
    end if;
    if public.omux_register_push(second_owner, fixture) then
        raise exception 'An unrelated owner could claim a registered token';
    end if;
    begin
        update public.omux_push_registrations set owner_id = second_owner where token = fixture;
        raise exception 'A direct write could still replace the owner';
    exception when check_violation then null;
    end;
    if not exists (select 1 from public.omux_push_registrations where token = fixture and owner_id = first_owner) then
        raise exception 'The original registration was lost';
    end if;
end;
$$;

reset role;
set local role authenticated;
set local "request.jwt.claim.sub" = '10000000-0000-0000-0000-000000000001';

do $$
begin
    if has_function_privilege('authenticated', 'public.omux_register_push(uuid, text)', 'EXECUTE') then
        raise exception 'An authenticated client could use the registration RPC directly';
    end if;
    insert into public.omux_account_devices (id, name)
        values ('10000000-0000-0000-0000-000000000003', 'Fixture Mac');
    if exists (select 1 from public.omux_account_devices where cardinality(pairing_links) <> 0) then
        raise exception 'Publishing presence created a pairing link';
    end if;
    begin
        update public.omux_account_devices set pairing_links = array['synthetic-fixture'];
        raise exception 'A legacy write could still store a pairing link';
    exception when check_violation then null;
    end;
end;
$$;

rollback;
