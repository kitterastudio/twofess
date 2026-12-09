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
  raise notice 'STREAK FIX AND DEPTH OK';
end $$;

set role anon;
do $$ begin
  assert tf_notify_set('{"token":"x","off":[]}')->>'why' = 'auth', 'anon notify auth';
  assert tf_repair('{"token":"x"}')->>'why' = 'auth', 'anon repair auth';
  assert tf_depth('{"token":"x","depth":1}')->>'why' = 'auth', 'anon depth auth';
  begin perform tf_repair_plan(1); raise exception 'anon repair plan'; exception when insufficient_privilege then null; end;
  raise notice 'MORE ANON BOUNDARY OK';
end $$;
reset role;
