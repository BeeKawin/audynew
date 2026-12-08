-- Fixture accounts are supplied by the test transaction and rolled back.
insert into auth.users(id,email,raw_user_meta_data) values
('64200000-0000-4000-8000-000000000001','emotion-adult@invalid.test','{"name":"Teacher","age":30,"role":"teacher"}'),
('64200000-0000-4000-8000-000000000002','emotion-child@invalid.test','{"name":"Student","age":8,"role":"child"}');
insert into public.assignments(id,teacher_id,student_id,game_type,target_count,current_count,is_completed)
values ('64200000-0000-4000-8000-000000000003','64200000-0000-4000-8000-000000000001',
'64200000-0000-4000-8000-000000000002','emotion_mimic',2,0,false);

set local role authenticated;
select set_config('request.jwt.claim.sub','64200000-0000-4000-8000-000000000002',true);
do $$
declare
  child uuid := auth.uid();
  task uuid := '64200000-0000-4000-8000-000000000003';
  started timestamptz := now() - interval '1 minute';
  outcomes jsonb := '[{"target":"Sad","answer":"Happy","outcome":"uncertain","confidence":0.43},
    {"target":"Angry","answer":"Angry","outcome":"match","confidence":0.99},
    {"target":"Scared","answer":"Scared","outcome":"unavailable","confidence":null}]';
begin
  perform public.complete_emotion_play(child,started,now(),task,outcomes,2);
  perform public.complete_emotion_play(child,started,now(),task,outcomes,2);
  if (select count(*) from public.game_sessions where student_id=child and emotion_play_started=started) <> 1
    or (select current_count from public.assignments where id=task) is distinct from 1 then
    raise exception 'Duplicate or missing completion'; end if;
  if not exists(select 1 from public.game_sessions where student_id=child and emotion_play_started=started
      and game_type='emotion' and correct_actions=3 and total_actions=4 and emotion_rounds=outcomes)
    then raise exception 'Incorrect round totals'; end if;
  perform public.complete_emotion_play(child,started + interval '1 second',now(),null,outcomes,2);
  outcomes := '[{"target":"Happy","answer":"Sad","outcome":"manual_match","manual_expression":"Angry","confidence":null},
    {"target":"Scared","answer":"Scared","outcome":"manual_different","confidence":null},
    {"target":"Happy","answer":"Happy","outcome":"uncertain","confidence":0.4}]';
  perform public.complete_emotion_play(child,started + interval '2 seconds',now(),null,outcomes,1);
  if not exists(select 1 from public.game_sessions where student_id=child and emotion_rounds=outcomes
    and correct_actions=3 and total_actions=5) then raise exception 'Incorrect manual results'; end if;
  begin
    perform public.complete_emotion_play(child,started,now(),null,jsonb_set(outcomes,'{0,confidence}','1'),1);
    raise exception 'Accepted fabricated confidence';
  exception when raise_exception then
    if sqlerrm <> 'Invalid emotion round' then raise; end if;
  end;
  if (select current_count from public.assignments where id=task) is distinct from 1 then
    raise exception 'Free play changed an assignment'; end if;
  begin
    perform public.complete_emotion_play('64200000-0000-4000-8000-000000000001',started,now(),task,outcomes,2);
    raise exception 'Accepted a different account';
  exception when insufficient_privilege then null; end;
end $$;
