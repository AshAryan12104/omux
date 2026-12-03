begin;
insert into auth.users (id) values
    ('25a69e7b-a27d-42c6-81cc-2d9ad19cbc5a'),
    ('35a69e7b-a27d-42c6-81cc-2d9ad19cbc5a');

do $$
begin
    if has_table_privilege('anon', 'public.omux_account_devices', 'select') then
        raise exception 'Anonymous users can read the device directory';
    end if;
end;
$$;

set local role authenticated;
set local "request.jwt.claim.sub" = '25a69e7b-a27d-42c6-81cc-2d9ad19cbc5a';
insert into public.omux_account_devices (id, name, pairing_links, seen_at) values
    ('45a69e7b-a27d-42c6-81cc-2d9ad19cbc5a', 'Alice’s Mac',
     array['fixture-a'], '2000-01-01');

do $$
begin
    if (select count(*) from public.omux_account_devices
        where name = 'Alice’s Mac' and seen_at > now() - interval '1 minute') <> 1 then
        raise exception 'Owner could not find their own active Mac';
    end if;
end;
$$;

set local "request.jwt.claim.sub" = '35a69e7b-a27d-42c6-81cc-2d9ad19cbc5a';
do $$
begin
    if exists (select 1 from public.omux_account_devices) then
        raise exception 'Another account could see a private pairing link';
    end if;
    begin
        insert into public.omux_account_devices (id, owner_id, name, pairing_links) values
            ('55a69e7b-a27d-42c6-81cc-2d9ad19cbc5a', '25a69e7b-a27d-42c6-81cc-2d9ad19cbc5a',
             'Forged Mac', array['fixture-c']);
        raise exception 'Another account could publish a Mac for this owner';
    exception when insufficient_privilege then
        null;
    end;
end;
$$;

insert into public.omux_account_devices (id, owner_id, name, pairing_links) values
    ('45a69e7b-a27d-42c6-81cc-2d9ad19cbc5a', '35a69e7b-a27d-42c6-81cc-2d9ad19cbc5a',
     'Bob’s Mac', array['fixture-b'])
on conflict (owner_id, id) do update set pairing_links = excluded.pairing_links;

delete from public.omux_account_devices
where owner_id = '25a69e7b-a27d-42c6-81cc-2d9ad19cbc5a';

reset role;
do $$
begin
    if (select count(*) from public.omux_account_devices) <> 2 then
        raise exception 'Another account changed public device ownership or availability';
    end if;
end;
$$;

rollback;
