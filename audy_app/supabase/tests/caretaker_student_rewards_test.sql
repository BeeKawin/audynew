-- Run inside a transaction and roll back the fixture accounts.
insert into auth.users (id, email, raw_user_meta_data) values
  ('63400000-0000-4000-8000-000000000001', 'reward-adult@invalid.test', '{"name":"Caretaker","age":0,"role":"caretaker"}'),
  ('63400000-0000-4000-8000-000000000002', 'reward-child@invalid.test', '{"name":"Student A","age":8,"role":"child"}'),
  ('63400000-0000-4000-8000-000000000003', 'reward-other@invalid.test', '{"name":"Student B","age":9,"role":"child"}');

set local role authenticated;
select set_config('request.jwt.claim.sub', '63400000-0000-4000-8000-000000000001', true);
select public.caretaker_link_child('reward-child@invalid.test');
select public.caretaker_link_child('reward-other@invalid.test');
select public.caretaker_save_roster(
  1, array['63400000-0000-4000-8000-000000000002']::uuid[],
  (public.caretaker_roster()->>'revision')::int
);

select public.caretaker_create_student_reward(
  '63400000000040008000000000000010',
  '63400000-0000-4000-8000-000000000002', ' A park visit ', 'miniPuzzle', 1
);

do $$
begin
  begin
    perform public.caretaker_create_student_reward(
      gen_random_uuid(), '63400000-0000-4000-8000-000000000003', 'Prize', 'miniPuzzle', 1
    );
    raise exception 'Created a reward for a child outside the active care list';
  exception when insufficient_privilege then null; end;

  begin
    perform public.caretaker_create_student_reward(
      gen_random_uuid(), '63400000-0000-4000-8000-000000000002', 'Prize', 'sortingGame', 1
    );
    raise exception 'Created a reward for a retired game';
  exception when invalid_parameter_value then null; end;
end $$;

select public.caretaker_create_student_reward(
  gen_random_uuid(), '63400000-0000-4000-8000-000000000002', 'Second', 'miniPuzzle', 2
);
select public.caretaker_create_student_reward(
  gen_random_uuid(), '63400000-0000-4000-8000-000000000002', 'Third', 'miniPuzzle', 3
);
-- Retrying the first request succeeds even when all slots are occupied.
select public.caretaker_create_student_reward(
  '63400000-0000-4000-8000-000000000010',
  '63400000-0000-4000-8000-000000000002', 'A park visit', 'miniPuzzle', 1
);
do $$
begin
  begin
    perform public.caretaker_create_student_reward(
      gen_random_uuid(), '63400000-0000-4000-8000-000000000002', 'Fourth', 'miniPuzzle', 1
    );
    raise exception 'A fourth active reward was created';
  exception when raise_exception then
    if sqlerrm <> 'active_reward_limit' then raise; end if;
  end;
end $$;

select set_config('request.jwt.claim.sub', '63400000-0000-4000-8000-000000000003', true);
do $$
begin
  if exists (select from public.child_rewards) then
    raise exception 'Another student can see the rewards';
  end if;
  begin
    perform public.caretaker_create_student_reward(
      gen_random_uuid(), '63400000-0000-4000-8000-000000000003', 'Prize', 'miniPuzzle', 1
    );
    raise exception 'A student can create a reward';
  exception when insufficient_privilege then null; end;
end $$;

select set_config('request.jwt.claim.sub', '63400000-0000-4000-8000-000000000002', true);
do $$
begin
  if (select count(*) from public.child_rewards) <> 3 or not exists (
    select from public.child_rewards where id = '63400000-0000-4000-8000-000000000010'
      and prize = 'A park visit' and condition_type = 'miniPuzzle'
      and target_count = 1 and current_progress = 0 and not is_completed and not is_claimed
      and created_by = '63400000-0000-4000-8000-000000000001'
  ) then
    raise exception 'The student did not receive the expected fresh rewards';
  end if;
  update public.child_rewards set current_progress = 1, is_completed = true
    where id = '63400000-0000-4000-8000-000000000010';
  update public.child_rewards set is_claimed = true
    where id = '63400000-0000-4000-8000-000000000010';
  if not exists (
    select from public.child_rewards where id = '63400000-0000-4000-8000-000000000010'
      and current_progress = 1 and is_completed and is_claimed
  ) then
    raise exception 'The student could not complete and claim their reward';
  end if;
end $$;

select set_config('request.jwt.claim.sub', '63400000-0000-4000-8000-000000000001', true);
select public.caretaker_create_student_reward(
  gen_random_uuid(), '63400000-0000-4000-8000-000000000002', 'Fourth', 'miniPuzzle', 1
);
