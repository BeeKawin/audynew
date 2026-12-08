create function caretaker_private.create_student_reward(
  request_id uuid, target_child uuid, reward_prize text,
  reward_condition text, reward_target integer
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := caretaker_private.assert_adult();
  saved public.child_rewards;
begin
  if request_id is null or reward_prize is null
      or char_length(btrim(reward_prize)) not between 1 and 120
      or reward_condition is null
      or reward_condition not in ('emotionClassify', 'miniPuzzle', 'reading', 'socialChat')
      or reward_target is null or reward_target not between 1 and 20 then
    raise exception using errcode = '22023', message = 'Invalid reward';
  end if;

  perform 1 from public.caretaker_children c
    join public.profiles p on p.id = c.child_id
    where c.caretaker_id = actor and c.child_id = target_child
      and c.is_in_care and p.role = 'child'
    for share of c;
  if not found then
    raise exception using errcode = '42501', message = 'Child is not in your care list';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('child_rewards:' || target_child::text, 0));
  select * into saved from public.child_rewards where id = request_id;
  if found then
    if saved.child_id = target_child and saved.created_by = actor
        and saved.prize = btrim(reward_prize)
        and saved.condition_type = reward_condition and saved.target_count = reward_target then
      return;
    end if;
    raise exception using errcode = '22023', message = 'Invalid reward request';
  end if;

  if (select count(*) from public.child_rewards
      where child_id = target_child and not is_completed
        and condition_type not in ('sortingGame', 'reactionTime')) >= 3 then
    raise exception using errcode = 'P0001', message = 'active_reward_limit';
  end if;

  insert into public.child_rewards (id, child_id, created_by, prize, condition_type, target_count)
    values (request_id, target_child, actor, btrim(reward_prize), reward_condition, reward_target);
end $$;

create function public.caretaker_create_student_reward(
  request_id uuid, target_child uuid, reward_prize text,
  reward_condition text, reward_target integer
) returns void
language sql security invoker set search_path = '' as $$
  select caretaker_private.create_student_reward(
    request_id, target_child, reward_prize, reward_condition, reward_target
  )
$$;

revoke all on function caretaker_private.create_student_reward(uuid,uuid,text,text,integer),
  public.caretaker_create_student_reward(uuid,uuid,text,text,integer) from public, anon;
grant execute on function caretaker_private.create_student_reward(uuid,uuid,text,text,integer),
  public.caretaker_create_student_reward(uuid,uuid,text,text,integer) to authenticated;

notify pgrst, 'reload schema';
