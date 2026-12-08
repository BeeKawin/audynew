-- Run inside a transaction. The functions are called with ordinary client privileges.
set local role authenticated;
select set_config('request.jwt.claim.sub','64200000-0000-4000-8000-000000000002',true);
do $$
declare
  device text := 'ABCDEFGHJKLMNPQR';
  pin text := public.reserve_control_code(device);
  other text := public.reserve_control_code('ABCDEFGHJKLMNPQS');
begin
  if pin !~ '^[0-9]{4}$' or other=pin or public.reserve_control_code(device) is distinct from pin then
    raise exception 'Invalid or conflicting code'; end if;
  for i in 1..5 loop
    if public.resolve_control_code(pin) is distinct from device then raise exception 'Lookup failed'; end if;
  end loop;
  if public.resolve_control_code(pin) is not null then raise exception 'Lookup limit failed'; end if;
end $$;
reset role;
update caretaker_private.control_codes set expires_at=now()-interval '1 second' where handle='ABCDEFGHJKLMNPQR';
set local role authenticated;
select set_config('request.jwt.claim.sub','64200000-0000-4000-8000-000000000003',true);
do $$ begin
  if public.resolve_control_code('12X4') is not null then raise exception 'Invalid code accepted'; end if;
  begin
    perform 1 from caretaker_private.control_codes;
    raise exception 'Exposed device directory';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ declare expired_pin text; begin
  select code into strict expired_pin from caretaker_private.control_codes where handle='ABCDEFGHJKLMNPQR';
  if public.resolve_control_code(expired_pin) is not null then raise exception 'Expired code accepted'; end if;
end $$;
