-- Twofess хонхны тест (2026-12-09): tf_note, tf_notes, tf_notes_seen, tf_state.bell.
-- «NOTES TESTS PASSED», «NOTES ANON BOUNDARY OK» гэж хэвлэнэ.
-- ⛔ Амьд DB дээр ЗӨВХӨН гүйлгээ дотор:
--   { echo 'begin;'; cat db/twofess_notes_test.sql; echo 'rollback;'; } | ssh … 'cd /opt/games && docker compose exec -T db psql -U games -d games -q'
\set ON_ERROR_STOP 1
do $$
declare a jsonb; b jsonb; ta text; tb text; ma bigint; mb bigint; r jsonb; s jsonb; v_top bigint; v_new bigint;
begin
  a := tf_create('{"name":"Хонх","test":true}'); ta := a->>'token';
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Дуу')); tb := b->>'token';
  ma := tf_auth(ta); mb := tf_auth(tb);

  -- Хонх хоосон байхгүй: бүртгүүлэхэд тавтай морил, нэгдэхэд урьсан хүнд мөр
  r := tf_notes(json_build_object('token', ta));
  assert (r->>'ok')::boolean and jsonb_array_length(r->'items') = 2, 'welcome + join ' || r::text;
  assert r->'items'->0->>'kind' = 'join' and r->'items'->0->>'go' = 'today' and (r->'items'->0->>'new')::boolean
         and r->'items'->0->>'b' = 'Дуу чамтай нэгдлээ. Өнөөдрийн асуулт хүлээж байна.', 'join note body ' || r::text;
  assert r->'items'->1->>'kind' = 'system' and r->'items'->1->>'b' = 'Тавтай морил! Хайрт чинь нэгдэхэд энд мэдэгдэл гарна.', 'creator welcome ' || r::text;
  r := tf_notes(json_build_object('token', tb));
  assert jsonb_array_length(r->'items') = 1 and r->'items'->0->>'kind' = 'system', 'joiner welcome only ' || r::text;

  -- Өдрийн асуулт утасны мэдэгдэлгүй хүний хонхонд ч бичигдэнэ, push-д орохгүй
  update tf_members set notify_hour = 0, daily_sent = null where id in (ma, mb);
  assert not exists (select 1 from tf_push_daily(now()) d where d.member_id in (ma, mb)), 'no push rows without push';
  assert (select count(*) from tf_notes where member_id in (ma, mb) and kind = 'daily' and body like 'Өнөөдрийн асуулт:%') = 2, 'daily in bell';
  perform tf_push_daily(now());
  assert (select count(*) from tf_notes where member_id = ma and kind = 'daily') = 1, 'daily once a day';

  -- Хайрт хариулахад мөр нэмэгдэнэ, tf_state.bell тоолно; хариулахад өдрийн асуулт уншсан болно
  assert (tf_answer(json_build_object('token', tb, 'pos', 0, 'a', 'Дуугийн хариулт'))->>'ok')::boolean, 'b answers';
  assert exists (select 1 from tf_notes where member_id = mb and kind = 'daily' and read_at is not null), 'answer reads daily';
  update tf_notes set seen_at = now(), read_at = now() where member_id = ma and kind in ('system', 'daily');
  s := tf_state(json_build_object('token', ta));
  assert (s->>'bell')::int = 2, 'bell 2 ' || (s->>'bell');
  r := tf_notes(json_build_object('token', ta));
  assert r->'items'->0->>'kind' = 'answer' and r->'items'->0->>'b' = 'Дуу хариуллаа. Одоо чиний ээлж.', 'answer note ' || r::text;
  -- Хариултын бичвэр хонхонд ОРОХГҮЙ
  assert position('Дуугийн хариулт' in r::text) = 0, 'no answer text in bell';

  -- Мэдэгдлийн төрлийг унтраасан ч хонхонд гарна, утасны дараалалд орохгүй
  insert into tf_push (member_id, endpoint, p256dh, auth)
    values (ma, 'https://fcm.googleapis.com/notes-test', repeat('k', 60), repeat('a', 20));
  assert (tf_notify_set(json_build_object('token', ta, 'off', json_build_array('social')))->>'ok')::boolean, 'mute social';
  assert (tf_mood(json_build_object('token', tb, 'mood', 'love'))->>'ok')::boolean, 'b mood';
  r := tf_notes(json_build_object('token', ta));
  assert r->'items'->0->>'kind' = 'social' and r->'items'->0->>'b' like 'Дуу сэтгэл санаагаа хуваалцлаа:%', 'muted still in bell ' || r::text;
  assert not exists (select 1 from tf_push_queue where member_id = ma and body like '%сэтгэл санаа%'), 'muted no push';
  -- Түгжээтэй дэлгэцэд хувийн агуулга гарахгүй: сэтгэл санааны утга зөвхөн хонхонд
  perform tf_notify_set(json_build_object('token', tb, 'off', json_build_array()));
  insert into tf_push (member_id, endpoint, p256dh, auth) values (mb, 'https://fcm.googleapis.com/notes-test-b', repeat('k', 60), repeat('a', 20));
  assert (tf_mood(json_build_object('token', ta, 'mood', 'sad'))->>'ok')::boolean, 'a mood';
  assert (select body from tf_push_queue where member_id = mb order by id desc limit 1) = 'Хонх сэтгэл санаагаа хуваалцлаа.', 'generic push';
  assert (select body from tf_notes where member_id = mb order by id desc limit 1) like 'Хонх сэтгэл санаагаа хуваалцлаа: %Гунигтай', 'detail in bell';
  -- Унтраагаагүй төрөл утсанд ч очно
  assert (tf_answer(json_build_object('token', ta, 'pos', 0, 'a', 'Хонхны хариулт'))->>'ok')::boolean, 'a answers';
  assert exists (select 1 from tf_notes where member_id = ma and kind = 'answer' and read_at is not null and seen_at is not null), 'answering reads your-turn note';
  assert exists (select 1 from tf_notes where member_id = ma and kind = 'social' and read_at is null), 'other notes stay unread';
  update tf_notes set seen_at = null, read_at = null where member_id = ma;
  assert (tf_react(json_build_object('token', tb, 'k', 'd0', 'e', '❤️'))->>'ok')::boolean, 'b reacts';
  r := tf_notes(json_build_object('token', ta));
  assert r->'items'->0->>'go' = 'k:d0' and r->'items'->0->>'b' = 'Дуу чиний хариултад ❤️ дарлаа.', 'react note go ' || r::text;
  assert not exists (select 1 from tf_push_queue where member_id = ma and body like '%❤️%'), 'social muted push';
  assert exists (select 1 from tf_notes where member_id = mb and kind = 'answer'), 'b got answer note';

  -- Хоёр төлөв: нээхэд тоо арилна, мөр товштол «шинэ» хэвээр
  v_top := (r->'items'->0->>'id')::bigint;
  perform tf_notes_seen(json_build_object('token', ta, 'upto', v_top));
  assert (tf_state(json_build_object('token', ta))->>'bell')::int = 0, 'seen clears count';
  assert (tf_notes(json_build_object('token', ta))->'items'->0->>'new')::boolean, 'still unread after seen';
  assert (tf_notes_read(json_build_object('token', ta, 'id', v_top))->>'ok')::boolean, 'read one';
  assert not (tf_notes(json_build_object('token', ta))->'items'->0->>'new')::boolean, 'read one done';
  assert (tf_notes(json_build_object('token', ta))->'items'->1->>'new')::boolean, 'others unread';
  assert tf_notes_read(json_build_object('token', ta))->>'why' = 'bad', 'read needs id';
  perform tf_notes_read(json_build_object('token', tb, 'all', true));
  assert (tf_notes(json_build_object('token', ta))->'items'->1->>'new')::boolean, 'partner cannot read mine';
  assert (tf_notes_read(json_build_object('token', ta, 'all', true))->>'ok')::boolean, 'read all';
  assert not exists (select 1 from tf_notes where member_id = ma and read_at is null), 'all read';
  update tf_notes set seen_at = null, read_at = null where member_id = ma;
  r := tf_notes(json_build_object('token', ta));

  -- Нээхэд уншсанд тооцно, дараа ирсэн нь шинэ хэвээр
  v_top := (r->'items'->0->>'id')::bigint;
  assert tf_notes_seen(json_build_object('token', ta))->>'why' = 'bad', 'seen needs upto';
  assert (tf_notes_seen(json_build_object('token', ta, 'upto', v_top))->>'ok')::boolean, 'seen';
  assert (tf_state(json_build_object('token', ta))->>'bell')::int = 0, 'bell 0 after seen';
  perform tf_note(ma, 'Туршилтын мөр', 'play', 'quiz');
  select max(id) into v_new from tf_notes where member_id = ma;
  assert (tf_notes_seen(json_build_object('token', ta, 'upto', v_top))->>'ok')::boolean, 'old upto again';
  assert (select seen_at is null from tf_notes where id = v_new), 'later note stays new';
  assert (tf_state(json_build_object('token', ta))->>'bell')::int >= 1, 'bell counts later';
  -- Хайрт нь миний мөрийг уншсанд тооцож чадахгүй
  perform tf_notes_seen(json_build_object('token', tb, 'upto', v_new));
  assert (select seen_at is null from tf_notes where id = v_new), 'partner cannot mark mine';
  assert tf_notes('{"token":"x"}')->>'why' = 'auth', 'bad token';

  -- 60 хоногоос хуучин нь устна
  update tf_notes set created_at = now() - interval '61 days' where id = v_new;
  perform tf_notes(json_build_object('token', ta));
  assert not exists (select 1 from tf_notes where id = v_new), 'old note purged';

  -- Хосоо дуусгаад шинэ хос эхлүүлэхэд хуучин хосын мөр харагдахгүй
  assert (tf_end(json_build_object('token', tb))->>'ok')::boolean, 'end';
  r := tf_notes(json_build_object('token', ta));
  assert r->'items'->0->>'kind' = 'end', 'end note ' || r::text;
  assert (tf_restart(json_build_object('token', ta))->>'ok')::boolean, 'restart';
  assert jsonb_array_length(tf_notes(json_build_object('token', ta))->'items') = 0, 'fresh bell after restart';

  -- Бүртгэл устгахад өөрийн мөр устна
  assert (tf_delete_account(json_build_object('token', tb))->>'ok')::boolean, 'delete b';
  assert not exists (select 1 from tf_notes where member_id = mb), 'b notes deleted';
  -- Урилгын сануулга мэдэгдэлгүй хүний хонхонд ч гарна (нэг удаа)
  a := tf_create('{"name":"Ганцаар","test":true}');
  update tf_couples set created_at = now() - interval '30 hours' where id = (select couple_id from tf_members where id = tf_auth(a->>'token'));
  update tf_members set notify_hour = 0 where id = tf_auth(a->>'token');
  perform tf_push_daily(now()); perform tf_push_daily(now());
  assert (select count(*) from tf_notes where member_id = tf_auth(a->>'token') and kind = 'invite') = 1, 'invite once in bell';
  assert (select body from tf_notes where member_id = tf_auth(a->>'token') and kind = 'invite') = 'Хамт эхлэх бол хайртаа урь.', 'first invite copy';
  a := tf_create('{"name":"Урьсан","test":true}');
  update tf_couples set created_at = now() - interval '30 hours', invite_sent_at = now() - interval '28 hours'
    where id = (select couple_id from tf_members where id = tf_auth(a->>'token'));
  update tf_members set notify_hour = 0 where id = tf_auth(a->>'token');
  perform tf_push_daily(now());
  assert (select body from tf_notes where member_id = tf_auth(a->>'token') and kind = 'invite') =
    'Хайрт чинь хараахан нэгдээгүй байна. Хүсвэл урилгаа дахин илгээ.', 'repeat invite copy';
  raise notice 'NOTES TESTS PASSED';
end $$;

set role anon;
do $$ begin
  assert tf_notes('{"token":"x"}')->>'why' = 'auth', 'anon notes auth';
  assert tf_notes_seen('{"token":"x","upto":1}')->>'why' = 'auth', 'anon seen auth';
  assert tf_notes_read('{"token":"x","all":true}')->>'why' = 'auth', 'anon read auth';
  begin perform 1 from tf_notes; raise exception 'anon read notes'; exception when insufficient_privilege then null; end;
  begin perform tf_note(1, 'x', 'play', 'quiz'); raise exception 'anon tf_note'; exception when insufficient_privilege then null; end;
  raise notice 'NOTES ANON BOUNDARY OK';
end $$;
reset role;
