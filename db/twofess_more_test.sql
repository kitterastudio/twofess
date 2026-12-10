-- Twofess нэмэлт функцуудын тест (2026-12-09): мэдэгдлийн төрөл, хуанли, дараалал нөхөх, асуултын гүн, дурсамж, хариултын медиа.
-- «MORE TESTS PASSED», «MORE ANON BOUNDARY OK» гэж хэвлэнэ.
-- ⛔ Амьд DB дээр ЗӨВХӨН гүйлгээ дотор:
--   { echo 'begin;'; cat db/twofess_more_test.sql; echo 'rollback;'; } | ssh … 'cd /opt/games && docker compose exec -T db psql -U games -d games -q'
\set ON_ERROR_STOP 1
do $$
declare a jsonb; b jsonb; ta text; tb text; ma bigint; mb bigint; cid bigint; r jsonb; s jsonb; n int;
begin
  a := tf_create('{"name":"Мэдээ","test":true}'); ta := a->>'token';
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Сонор')); tb := b->>'token';
  ma := tf_auth(ta); mb := tf_auth(tb);
  select couple_id into cid from tf_members where id = ma;
  insert into tf_push (member_id, endpoint, p256dh, auth)
    values (ma, 'https://fcm.googleapis.com/x-more-a', repeat('k', 60), repeat('a', 20)),
           (mb, 'https://fcm.googleapis.com/x-more-b', repeat('k', 60), repeat('a', 20));

  -- Мэдэгдлийн төрөл: танихгүй төрөл хаягдана, унтраасан төрөл очихгүй
  r := tf_notify_set(json_build_object('token', tb, 'off', json_build_array('answer', 'nudge', 'daily', 'xxx')));
  assert (r->>'ok')::boolean and r->'off' = '["answer", "daily", "nudge"]'::jsonb, 'notify set ' || r::text;
  assert tf_notify_set(json_build_object('token', tb, 'off', 'answer'))->>'why' = 'bad', 'notify bad';
  assert tf_state(json_build_object('token', tb))->'notify_off' = '["answer", "daily", "nudge"]'::jsonb, 'state notify_off';
  select count(*) into n from tf_push_queue where member_id = mb;
  assert (tf_answer(json_build_object('token', ta, 'pos', 0, 'a', 'х'))->>'ok')::boolean, 'answer a';
  assert (select count(*) from tf_push_queue where member_id = mb) = n, 'answer push suppressed';
  assert not (tf_state(json_build_object('token', ta))->>'partner_push')::boolean, 'partner_push false when nudge off';
  assert tf_nudge(json_build_object('token', ta))->>'why' in ('nopush', 'done'), 'nudge off';
  update tf_members set notify_hour = 6, daily_sent = null where id in (ma, mb);
  assert not exists (select 1 from tf_push_daily(now() + interval '1 day') d where d.member_id = mb), 'daily suppressed';
  -- Буцааж асаавал очно; чухал мэдэгдэл (хос дуусгах) үргэлж очно
  perform tf_notify_set(json_build_object('token', tb, 'off', json_build_array('social', 'play', 'streak', 'answer', 'nudge', 'daily')));
  perform tf_end(json_build_object('token', ta));
  assert (select body from tf_push_queue where member_id = mb order by id desc limit 1) like '%хосоо дуусгалаа%', 'essential push always';
  raise notice 'MORE TESTS PASSED';
end $$;

-- Хуанли, дараалал нөхөх, асуултын гүн
do $$
declare a jsonb; b jsonb; ta text; tb text; ma bigint; mb bigint; cid bigint; s jsonb; r jsonb; sk record; d int; v_next int;
begin
  a := tf_create('{"name":"Нөхөх","test":true}'); ta := a->>'token';
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Дараа')); tb := b->>'token';
  ma := tf_auth(ta); mb := tf_auth(tb);
  select couple_id into cid from tf_members where id = ma;
  -- 6, 5, 4 өдрийн өмнө хоёулаа хариулсан (3 өдөр), 3 ба 2 өдрийн өмнө алгассан, өчигдөр хоёулаа хариулсан
  insert into tf_answers (member_id, couple_id, pos, a, created_at) values
    (ma, cid, 0, 'a', now() - interval '6 days'), (mb, cid, 0, 'b', now() - interval '6 days'),
    (ma, cid, 1, 'a', now() - interval '5 days'), (mb, cid, 1, 'b', now() - interval '5 days'),
    (ma, cid, 2, 'a', now() - interval '4 days'), (mb, cid, 2, 'b', now() - interval '4 days'),
    (ma, cid, 3, 'a', now() - interval '1 day'),  (mb, cid, 3, 'b', now() - interval '1 day');
  update tf_couples set cur = 3, done_day = tf_today() - 1 where id = cid;
  select * into sk from tf_streak(cid);
  assert sk.streak = 1 and sk.best = 3, 'broken streak ' || sk.streak || '/' || sk.best;
  s := tf_state(json_build_object('token', ta));
  assert (s->>'repair')::int = 2, 'repair offer ' || (s->>'repair');
  assert jsonb_array_length(s->'cal') >= 4 and jsonb_array_length(s->'cal_done') >= 4, 'calendar ' || (s->'cal')::text;
  r := tf_repair(json_build_object('token', tb));
  assert (r->>'ok')::boolean and (r->>'streak')::int = 6, 'repair ok ' || r::text;
  assert tf_repair(json_build_object('token', ta))->>'why' = 'none', 'once a month';
  assert (tf_state(json_build_object('token', ta))->>'repair')::int = 0, 'no more repair';
  assert exists (select 1 from jsonb_array_elements(tf_state(json_build_object('token', ta))->'cal_done') e where (e->>'f')::boolean), 'fix day in calendar';

  -- Асуултын гүн: хөнгөн л сонговол дараагийн асуулт хөнгөн
  assert tf_depth(json_build_object('token', ta, 'depth', 5))->>'why' = 'bad', 'depth bad';
  assert (tf_depth(json_build_object('token', ta, 'depth', 1))->>'ok')::boolean, 'depth set';
  assert (tf_state(json_build_object('token', tb))->>'depth')::int = 1, 'depth shared';
  v_next := tf_next_pos(cid);
  assert (select depth from tf_questions where pos = v_next) = 1, 'next is light';
  update tf_couples set done_day = tf_today() - 1 where id = cid;
  perform tf_advance(cid);
  assert (select q.depth from tf_couples c join tf_questions q on q.pos = c.cur where c.id = cid) = 1, 'advanced to light';
  -- Одоогийн асуулт гүн бөгөөд хэн ч хариулаагүй бол гүнээ багасгахад солигдоно
  update tf_couples set cur = (select min(pos) from tf_questions where depth = 3 and pos > 3), depth = 3, done_day = null where id = cid;
  perform tf_depth(json_build_object('token', ta, 'depth', 2));
  assert (select q.depth from tf_couples c join tf_questions q on q.pos = c.cur where c.id = cid) <= 2, 'deep current replaced';
  -- Гүнийг үгээр ангилах (2026-12-10): «байдаг» нь «айдаг» биш, том үсгээр эхэлсэн түлхүүр үг ч таарна
  assert (select depth from tf_questions where pos = 139) = 2 and (select depth from tf_questions where pos = 335) = 2, 'байдаг is not fear';
  assert (select depth from tf_questions where pos = 293) = 3 and (select depth from tf_questions where pos = 83) = 3, 'capitalised deep keyword';
  raise notice 'STREAK FIX AND DEPTH OK';
end $$;

-- Зураг, дуу хоолойгоор хариулах; дурсамж
do $$
declare a jsonb; b jsonb; ta text; tb text; ma bigint; mb bigint; cid bigint; r jsonb; s jsonb; v_img text; v_aud text;
  id1 bigint; id2 bigint; id3 bigint; v_pos int;
begin
  v_img := encode(decode('ffd8ffe0', 'hex') || convert_to(repeat('x', 300), 'UTF8'), 'base64');
  v_aud := encode(convert_to(repeat('a', 400), 'UTF8'), 'base64');
  a := tf_create('{"name":"Зураг","test":true}'); ta := a->>'token';
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Дуу')); tb := b->>'token';
  ma := tf_auth(ta); mb := tf_auth(tb);
  select couple_id, (select cur from tf_couples where id = couple_id) into cid, v_pos from tf_members where id = ma;
  assert tf_media_put(json_build_object('token', ta, 'kind', 'photo', 'mime', 'audio/webm', 'b64', v_img))->>'why' = 'bad', 'kind/mime mismatch';
  assert tf_media_put(json_build_object('token', ta, 'kind', 'photo', 'mime', 'image/jpeg', 'b64', 'not base64!!'))->>'why' = 'bad', 'bad b64';
  r := tf_media_put(json_build_object('token', ta, 'kind', 'photo', 'mime', 'image/jpeg', 'b64', v_img));
  assert (r->>'ok')::boolean, 'put photo ' || r::text; id1 := (r->>'id')::bigint;
  r := tf_media_put(json_build_object('token', tb, 'kind', 'voice', 'mime', 'audio/webm;codecs=opus', 'b64', v_aud));
  assert (r->>'ok')::boolean, 'put voice ' || r::text; id2 := (r->>'id')::bigint;
  -- Өөр хүний медиаг хариултад хавсаргахгүй
  assert tf_answer(json_build_object('token', ta, 'pos', v_pos, 'a', '', 'media', id2))->>'why' = 'media', 'foreign media';
  r := tf_answer(json_build_object('token', ta, 'pos', v_pos, 'a', '', 'media', id1));
  assert (r->>'ok')::boolean, 'answer with photo ' || r::text;
  assert (select t.a from tf_answers t where t.member_id = ma and t.pos = v_pos) = '📷 Зураг', 'placeholder text';
  -- Хайрт нь хариулаагүй байхад миний зургийг харахгүй, би хайртынхыг харахгүй
  assert tf_media_get(json_build_object('token', tb, 'id', id1))->>'why' = 'gone', 'partner cannot see before answering';
  assert (tf_media_get(json_build_object('token', ta, 'id', id1))->>'ok')::boolean, 'own media';
  r := tf_answer(json_build_object('token', tb, 'pos', v_pos, 'a', 'дуугаар', 'media', id2));
  assert (r->>'ok')::boolean, 'answer voice ' || r::text;
  r := tf_media_get(json_build_object('token', tb, 'id', id1));
  assert (r->>'ok')::boolean and r->>'kind' = 'photo' and decode(r->>'b64', 'base64') = decode(v_img, 'base64'), 'partner sees after answering';
  s := tf_state(json_build_object('token', ta));
  assert (s->'mine_media'->>'id')::bigint = id1 and (s->'theirs_media'->>'k') = 'voice', 'state media ' || s::text;
  -- Нэг медиа хоёр газар хэрэглэгдэхгүй
  assert tf_memory_add(json_build_object('token', ta, 'day', tf_today(), 'title', 'x', 'media', id1))->>'why' = 'media', 'reuse media';
  -- Дурсамж
  r := tf_media_put(json_build_object('token', ta, 'kind', 'photo', 'mime', 'image/jpeg', 'b64', v_img)); id3 := (r->>'id')::bigint;
  assert tf_memory_add(json_build_object('token', ta, 'day', tf_today() + 1, 'title', 'Ирээдүй'))->>'why' = 'bad', 'future day';
  assert tf_memory_add(json_build_object('token', ta, 'day', tf_today(), 'title', '   '))->>'why' = 'len', 'empty title';
  r := tf_memory_add(json_build_object('token', ta, 'day', '2025-06-01', 'title', 'Анхны аялал', 'note', 'Тэрэлж', 'media', id3));
  assert (r->>'ok')::boolean, 'memory add ' || r::text;
  r := tf_memories(json_build_object('token', tb));
  assert jsonb_array_length(r->'list') = 1 and r->'list'->0->>'title' = 'Анхны аялал' and not (r->'list'->0->>'mine')::boolean, 'partner lists ' || r::text;
  assert (tf_media_get(json_build_object('token', tb, 'id', id3))->>'ok')::boolean, 'memory photo shared';
  assert tf_memory_del(json_build_object('token', tb, 'id', (r->'list'->0->>'id')))->>'why' = 'gone', 'cannot delete partner memory';
  assert (tf_memory_del(json_build_object('token', ta, 'id', (r->'list'->0->>'id')))->>'ok')::boolean, 'delete own memory';
  assert not exists (select 1 from tf_media where id = id3), 'memory photo deleted';
  -- Дууссан хос: медиа, дурсамж хаагдана; бүртгэл устгахад медиа устана
  perform tf_end(json_build_object('token', ta));
  assert tf_media_get(json_build_object('token', tb, 'id', id1))->>'why' = 'gone', 'ended hides media';
  assert tf_memories(json_build_object('token', tb))->>'why' = 'ended', 'ended hides memories';
  perform tf_delete_account(json_build_object('token', ta));
  assert not exists (select 1 from tf_media where id = id1), 'account delete removes media';
  raise notice 'MEDIA AND MEMORIES OK';
end $$;

-- Урилга, хосын тухай, сэтгэл санаа, уулзалт, урилгын сануулга (2026-12-09)
do $$
declare a jsonb; b jsonb; ta text; tb text; ma bigint; mb bigint; cid bigint; r jsonb; s jsonb; n int; c2 jsonb; c2id bigint; m2 bigint;
begin
  a := tf_create('{"name":"Профайл","test":true}'); ta := a->>'token'; ma := tf_auth(ta);
  select couple_id into cid from tf_members where id = ma;
  -- Урилга илгээсэн цаг нэг л удаа тавигдана
  assert (tf_invited(json_build_object('token', ta))->>'ok')::boolean, 'invited';
  assert (select invite_sent_at is not null from tf_couples where id = cid), 'invite_sent_at set';
  s := tf_state(json_build_object('token', ta));
  assert (s->>'alone_h')::int = 0, 'alone hours ' || s::text;
  -- Урилгын сануулга: 24 цагийн дараа нэг л удаа, мэдэгдэл асаасан бол
  update tf_couples set created_at = now() - interval '25 hours' where id = cid;
  update tf_members set notify_hour = 0 where id = ma;
  insert into tf_push (member_id, endpoint, p256dh, auth) values (ma, 'https://fcm.googleapis.com/x-inv-test', repeat('k', 60), repeat('a', 20));
  select count(*) into n from tf_push_daily(now()) d where d.member_id = ma and d.body like 'Хайрт чинь хараахан нэгдээгүй%';
  assert n = 1, 'invite reminder once ' || n;
  select count(*) into n from tf_push_daily(now()) d where d.member_id = ma;
  assert n = 0, 'invite reminder not repeated ' || n;
  -- Хосын тухай: анх «1 жил хүрэхгүй» гэвэл гүн «Дунд», дараа нь солиход гүн хөдлөхгүй
  assert tf_profile(json_build_object('token', ta, 'together', 'xx'))->>'why' = 'bad', 'bad together';
  assert tf_profile(json_build_object('token', ta))->>'why' = 'bad', 'empty profile';
  r := tf_profile(json_build_object('token', ta, 'together', 'lt1'));
  assert (r->>'ok')::boolean and (r->>'depth')::int = 2, 'lt1 depth 2 ' || r::text;
  r := tf_profile(json_build_object('token', ta, 'together', '10p', 'living', 'far'));
  assert (r->>'depth')::int = 2, 'depth kept ' || r::text;
  s := tf_state(json_build_object('token', ta));
  assert s->>'together' = '10p' and s->>'living' = 'far', 'profile in state ' || s::text;
  -- Хамт амьдардаг хосын асуулт тусдаа амьдардаг хост очихгүй
  update tf_couples set depth = 3, cur = 83 where id = cid;
  assert tf_next_pos(cid) = 85, 'far skips cohab q ' || tf_next_pos(cid);
  perform tf_profile(json_build_object('token', ta, 'living', 'together'));
  assert tf_next_pos(cid) = 84, 'together gets cohab q ' || tf_next_pos(cid);
  update tf_couples set cur = 0 where id = cid;
  -- Гараар тавьсан гүнийг «1 жил хүрэхгүй» хөндөхгүй
  c2 := tf_create('{"name":"Гүн","test":true}'); m2 := tf_auth(c2->>'token');
  select couple_id into c2id from tf_members where id = m2;
  perform tf_depth(json_build_object('token', c2->>'token', 'depth', 1));
  assert (tf_profile(json_build_object('token', c2->>'token', 'together', 'lt1'))->>'depth')::int = 1, 'manual depth kept';
  -- Сэтгэл санаа: хайрт нь өдрийн анхных дээр л мэдэгдэл авна
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Хайрт')); tb := b->>'token'; mb := tf_auth(tb);
  insert into tf_push (member_id, endpoint, p256dh, auth) values (mb, 'https://fcm.googleapis.com/y-inv-test', repeat('k', 60), repeat('a', 20));
  assert tf_mood(json_build_object('token', ta, 'mood', 'meh'))->>'why' = 'bad', 'bad mood';
  assert (tf_mood(json_build_object('token', ta, 'mood', 'sad'))->>'ok')::boolean, 'mood';
  -- Түгжээтэй дэлгэцэд сэтгэл санааны утга гарахгүй (аудит 2026-12-09), утга нь зөвхөн хонхонд.
  assert (select count(*) from tf_push_queue where member_id = mb and body = 'Профайл сэтгэл санаагаа хуваалцлаа.') = 1, 'mood push';
  assert (select count(*) from tf_notes where member_id = mb and body like 'Профайл сэтгэл санаагаа хуваалцлаа: 😔%') = 1, 'mood in bell';
  assert (tf_mood(json_build_object('token', ta, 'mood', 'happy'))->>'ok')::boolean, 'mood change';
  assert (select count(*) from tf_push_queue where member_id = mb and body like 'Профайл сэтгэл санаагаа%') = 1, 'mood change no push';
  s := tf_state(json_build_object('token', tb));
  assert s->>'mood_them' = 'happy' and s->'mood_me' = 'null'::jsonb and s->'alone_h' = 'null'::jsonb, 'mood state ' || s::text;
  -- Уулзалт: өнгөрсөн, 2 жилээс хол огноо болохгүй; арилгаж болно
  assert tf_meet(json_build_object('token', ta, 'day', tf_today() - 1))->>'why' = 'bad', 'past meet';
  assert tf_meet(json_build_object('token', ta, 'day', tf_today() + 800))->>'why' = 'bad', 'far meet';
  r := tf_meet(json_build_object('token', ta, 'day', tf_today() + 12));
  assert (r->>'ok')::boolean and r->>'meet' = to_char(tf_today() + 12, 'YYYY-MM-DD'), 'meet ' || r::text;
  assert tf_state(json_build_object('token', tb))->>'meet' = to_char(tf_today() + 12, 'YYYY-MM-DD'), 'partner sees meet';
  assert (select count(*) from tf_push_queue where member_id = mb and body like 'Профайл дараагийн уулзалтын%') = 1, 'meet push';
  update tf_couples set meet_on = tf_today() - 1 where id = cid;
  assert tf_state(json_build_object('token', tb))->'meet' = 'null'::jsonb, 'past meet hidden';
  assert (tf_meet(json_build_object('token', ta, 'day', null))->>'ok')::boolean, 'clear meet';
  -- Баярын багц улирлын тэмдэгтэй
  assert (select season from tf_packs where id = 'ann') = 'anniv' and (select count(*) from tf_pack_q where pack = 'tsagaan') = 12, 'holiday packs';
  -- Бүртгэл устгахад сэтгэл санаа устна
  perform tf_delete_account(json_build_object('token', ta));
  assert not exists (select 1 from tf_moods where member_id = ma), 'moods deleted';
  raise notice 'PROFILE MOOD MEET OK';
end $$;

-- Бүртгүүлэхээс өмнө хариулах (2026-12-09): эхний асуулт, урилгын асуулт, зочны алхам
do $$
declare a jsonb; r jsonb; n int;
begin
  r := tf_info('{}');
  assert r->>'q0' = (select replace(q, '{n}', 'хайрт чинь') from tf_questions where pos = 0), 'q0 ' || r::text;
  a := tf_create('{"name":"Урилга","test":true}');
  r := tf_join(json_build_object('invite', a->>'invite'));
  assert (r->>'check')::boolean and (r->>'pos')::int = 0 and r->>'q' is not null and not (r->>'answered')::boolean, 'join check ' || r::text;
  assert r->'a' is null and r->'answer' is null, 'no answer leak';
  perform tf_answer(json_build_object('token', a->>'token', 'pos', 0, 'a', 'нууц хариулт'));
  r := tf_join(json_build_object('invite', a->>'invite'));
  assert (r->>'answered')::boolean and position('нууц хариулт' in r::text) = 0, 'answered, no leak ' || r::text;
  -- Зочны алхам: төрөл бүр нэг удаа, буруу утгыг хүлээхгүй
  assert tf_visit('{"device":"e2etestdev01","kind":"nope"}')->>'why' = 'bad', 'bad kind';
  assert tf_visit('{"device":"Ab!","kind":"home"}')->>'why' = 'bad', 'bad device';
  assert (tf_visit('{"device":"e2etestdev01","kind":"home","src":"facebook"}')->>'ok')::boolean, 'visit home';
  assert (tf_visit('{"device":"e2etestdev01","kind":"home","src":"direct"}')->>'ok')::boolean, 'visit home again';
  select count(*) into n from tf_visits where device = 'e2etestdev01';
  assert n = 1 and (select src from tf_visits where device = 'e2etestdev01') = 'facebook', 'visit once ' || n;
  assert (tf_visit('{"device":"e2etestdev01","kind":"try"}')->>'ok')::boolean, 'visit try';
  assert (select count(*) from tf_visits where device = 'e2etestdev01') = 2, 'try recorded';
  raise notice 'TRY BEFORE SIGNUP OK';
end $$;

set role anon;
do $$ begin
  assert tf_notify_set('{"token":"x","off":[]}')->>'why' = 'auth', 'anon notify auth';
  assert tf_repair('{"token":"x"}')->>'why' = 'auth', 'anon repair auth';
  assert tf_depth('{"token":"x","depth":1}')->>'why' = 'auth', 'anon depth auth';
  assert tf_media_put('{"token":"x","kind":"photo"}')->>'why' = 'auth', 'anon media put';
  assert tf_media_get('{"token":"x","id":1}')->>'why' = 'auth', 'anon media get';
  assert tf_memories('{"token":"x"}')->>'why' = 'auth', 'anon memories';
  assert tf_invited('{"token":"x"}')->>'why' = 'auth', 'anon invited';
  assert tf_profile('{"token":"x","living":"far"}')->>'why' = 'auth', 'anon profile';
  assert tf_mood('{"token":"x","mood":"sad"}')->>'why' = 'auth', 'anon mood';
  assert tf_meet('{"token":"x"}')->>'why' = 'auth', 'anon meet';
  begin perform 1 from tf_moods; raise exception 'anon read moods'; exception when insufficient_privilege then null; end;
  begin perform 1 from tf_visits; raise exception 'anon read visits'; exception when insufficient_privilege then null; end;
  begin perform 1 from tf_media; raise exception 'anon read media'; exception when insufficient_privilege then null; end;
  begin perform tf_repair_plan(1); raise exception 'anon repair plan'; exception when insufficient_privilege then null; end;
  raise notice 'MORE ANON BOUNDARY OK';
end $$;
reset role;
