create table public.omux_push_registrations (
    token text primary key check (length(token) between 20 and 4096),
    owner_id uuid not null references auth.users(id) on delete cascade,
    updated_at timestamptz not null default now()
);
create index on public.omux_push_registrations (owner_id, updated_at desc);

create table public.omux_push_events (
    owner_id uuid not null references auth.users(id) on delete cascade,
    event_id uuid not null,
    sent_at timestamptz not null default now(),
    primary key (owner_id, event_id)
);
create index on public.omux_push_events (owner_id, sent_at);

alter table public.omux_push_registrations enable row level security;
alter table public.omux_push_events enable row level security;
revoke all on public.omux_push_registrations, public.omux_push_events from public, anon, authenticated;
grant select, insert, update, delete on public.omux_push_registrations, public.omux_push_events to service_role;

create function public.omux_claim_push(p_owner uuid, p_device uuid, p_event uuid)
returns table (token text)
language plpgsql security definer set search_path = ''
as $$
begin
    perform 1 from public.omux_account_devices
    where owner_id = p_owner and id = p_device and seen_at > now() - interval '90 seconds';
    if not found then return; end if;

    -- Serialize the per-account limit across all of the owner's Macs.
    perform pg_advisory_xact_lock(hashtextextended(p_owner::text, 0));
    delete from public.omux_push_events where owner_id = p_owner and sent_at < now() - interval '1 day';
    if (select count(*) from public.omux_push_events
        where owner_id = p_owner and sent_at > now() - interval '1 minute') >= 15 then
        return;
    end if;

    insert into public.omux_push_events (owner_id, event_id) values (p_owner, p_event)
    on conflict (owner_id, event_id) do nothing;
    if not found then return; end if;

    return query select r.token from public.omux_push_registrations as r
        where r.owner_id = p_owner and r.updated_at > now() - interval '60 days'
        order by r.updated_at desc limit 10;
end;
$$;
revoke all on function public.omux_claim_push(uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.omux_claim_push(uuid, uuid, uuid) to service_role;
