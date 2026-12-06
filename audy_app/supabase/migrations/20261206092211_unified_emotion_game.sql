-- Existing assignments and earned scores keep their identity and progress.
update public.child_game_configs
set payload = payload || '{"choice_count":4,"target_emotions":["happy","sad","angry","scared"]}'::jsonb,
    revision = revision + 1, updated_at = now()
where game_key = 'emotion' and (payload->>'choice_count')::int <> 4;

alter table public.child_game_configs add constraint emotion_has_four_choices check (
  game_key <> 'emotion' or (payload->>'choice_count' = '4' and jsonb_array_length(payload->'target_emotions') = 4)
);

alter table public.game_sessions add column emotion_play_started timestamptz,
  add column emotion_rounds jsonb;
create unique index game_sessions_emotion_play on public.game_sessions(student_id,emotion_play_started)
  where emotion_play_started is not null;

create function caretaker_private.complete_emotion_play(expected_child uuid, play_started timestamptz,
  play_ended timestamptz, assigned_task uuid, rounds jsonb, earned_stars int)
returns void language plpgsql security definer set search_path='' as $$
declare
  actor uuid := auth.uid();
  item jsonb;
  hits int := 0;
  attempts int := 0;
  inserted int;
begin
  if actor is null or expected_child is distinct from actor or not exists (
    select 1 from public.profiles where id=actor and role='child'
  ) then raise insufficient_privilege; end if;
  if play_started is null or play_ended is null or play_ended < play_started or
    jsonb_typeof(rounds) is distinct from 'array' or jsonb_array_length(rounds) not in (1,3,5)
    or earned_stars is null or earned_stars not between 0 and 3 then
    raise exception 'Invalid emotion play';
  end if;
  for item in select value from jsonb_array_elements(rounds) loop
    if jsonb_typeof(item) <> 'object' or not (item ?& array['target','answer','outcome','confidence'])
       or coalesce(item->>'target','') not in ('Happy','Sad','Angry','Scared')
       or coalesce(item->>'answer','') not in ('Happy','Sad','Angry','Scared')
       or coalesce(item->>'outcome','') not in ('match','different','uncertain','unavailable')
       or (item - array['target','answer','outcome','confidence']) <> '{}'::jsonb
       or (item->>'outcome' <> 'unavailable' and (jsonb_typeof(item->'confidence') <> 'number'
           or (item->>'confidence')::numeric not between 0 and 1))
       or (item->>'outcome'='unavailable' and item->>'confidence' is not null)
       then raise exception 'Invalid emotion round'; end if;
    hits := hits + (item->>'target'=item->>'answer')::int + (item->>'outcome'='match')::int;
    attempts := attempts + 1 + (item->>'outcome' in ('match','different'))::int;
  end loop;
  insert into public.game_sessions(student_id,game_type,correct_actions,total_actions,accuracy_percent,
      stars_earned,duration_seconds,session_ended_at,emotion_play_started,emotion_rounds)
  values(actor,'emotion',hits,attempts,round(100.0*hits/attempts),earned_stars,
      least(2147483647,extract(epoch from play_ended-play_started)),play_ended,play_started,rounds)
  on conflict (student_id,emotion_play_started) where emotion_play_started is not null do nothing;
  get diagnostics inserted = row_count;
  if inserted=1 and assigned_task is not null then
    update public.assignments set current_count=least(target_count,current_count+1),
      is_completed=(current_count+1>=target_count)
    where id=assigned_task and student_id=actor and game_type in ('emotion','emotion_classify','emotion_mimic')
      and current_count<target_count;
  end if;
end;
$$;
create function public.complete_emotion_play(expected_child uuid, play_started timestamptz, play_ended timestamptz,
  assigned_task uuid, rounds jsonb, earned_stars int) returns void
language sql security invoker set search_path='' as $$
 select caretaker_private.complete_emotion_play(expected_child,play_started,play_ended,assigned_task,rounds,earned_stars);
$$;
revoke all on function caretaker_private.complete_emotion_play(uuid,timestamptz,timestamptz,uuid,jsonb,int),
 public.complete_emotion_play(uuid,timestamptz,timestamptz,uuid,jsonb,int) from public,anon;
grant execute on function caretaker_private.complete_emotion_play(uuid,timestamptz,timestamptz,uuid,jsonb,int),
 public.complete_emotion_play(uuid,timestamptz,timestamptz,uuid,jsonb,int) to authenticated;
