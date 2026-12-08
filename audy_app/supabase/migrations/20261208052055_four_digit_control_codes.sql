-- Short-lived aliases for per-instance Realtime topics. Neither table is exposed through the API.
create table caretaker_private.control_codes (
  code text primary key check (code ~ '^[0-9]{4}$'),
  handle text unique not null,
  owner_id uuid not null,
  expires_at timestamptz not null
);
create table caretaker_private.control_code_attempts (
  actor uuid primary key,
  started_at timestamptz not null,
  attempts integer not null
);
revoke all on caretaker_private.control_codes, caretaker_private.control_code_attempts
  from public, anon, authenticated;

create function caretaker_private.reserve_control_code(device_handle text)
returns text language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  pin text;
  first_pin int;
begin
  if actor is null then raise insufficient_privilege; end if;
  if device_handle is null or device_handle !~ '^[2-9A-HJ-NP-Z]{16}$' then
    raise exception 'Invalid device handle';
  end if;
  perform pg_advisory_xact_lock(83140522);
  delete from caretaker_private.control_codes where expires_at <= now();
  update caretaker_private.control_codes set expires_at = now() + interval '10 minutes'
    where handle = device_handle and owner_id = actor returning code into pin;
  if found then return pin; end if;
  if (select count(*) from caretaker_private.control_codes where owner_id=actor) >= 16 then
    raise exception 'Too many active devices';
  end if;
  first_pin := floor(random()*10000)::int;
  select lpad(((first_pin + n) % 10000)::text,4,'0') into pin from generate_series(0,9999) n
    where not exists(select 1 from caretaker_private.control_codes c
      where c.code = lpad(((first_pin + n) % 10000)::text,4,'0')) order by n limit 1;
  if pin is null then raise exception 'No available device codes'; end if;
  insert into caretaker_private.control_codes values(pin,device_handle,actor,now()+interval '10 minutes');
  return pin;
end $$;

create function caretaker_private.resolve_control_code(device_code text)
returns text language plpgsql security definer set search_path = '' as $$
declare
  actor_id uuid := auth.uid();
  tries int;
begin
  if actor_id is null then raise insufficient_privilege; end if;
  if device_code is null or device_code !~ '^[0-9]{4}$' then return null; end if;
  insert into caretaker_private.control_code_attempts as a values(actor_id,now(),1)
    on conflict(actor) do update set
      attempts = case when a.started_at <= now()-interval '1 minute' then 1 else least(a.attempts+1,6) end,
      started_at = case when a.started_at <= now()-interval '1 minute' then now() else a.started_at end
    returning attempts into tries;
  if tries > 5 then return null; end if;
  return (select handle from caretaker_private.control_codes where code=device_code and expires_at>now());
end $$;

create function public.reserve_control_code(device_handle text)
returns text language sql security invoker set search_path='' as $$
  select caretaker_private.reserve_control_code(device_handle);
$$;
create function public.resolve_control_code(device_code text)
returns text language sql security invoker set search_path='' as $$
  select caretaker_private.resolve_control_code(device_code);
$$;
revoke all on function public.reserve_control_code(text), public.resolve_control_code(text),
  caretaker_private.reserve_control_code(text), caretaker_private.resolve_control_code(text) from public,anon;
grant execute on function public.reserve_control_code(text), public.resolve_control_code(text),
  caretaker_private.reserve_control_code(text), caretaker_private.resolve_control_code(text) to authenticated;
