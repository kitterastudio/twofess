-- Twofess дараалсан өдөр ба хайртаа сануулах SQL-ийн тест (2026-12-08). Алдаа гарвал зогсоно, «STREAK TESTS PASSED» гэж хэвлэнэ.
-- ⛔ Амьд DB дээр ЗӨВХӨН гүйлгээ дотор (тест хос үүсгэдэг):
--   { echo 'begin;'; cat db/twofess_streak_test.sql; echo 'rollback;'; } | ssh … 'cd /opt/games && docker compose exec -T db psql -U games -d games -q'
-- Түр локал Postgres дээр (anon, authenticated үүрэг үүсгээд) twofess.sql, twofess_questions.sql-ийн дараа шууд ажиллуулж болно.
\set ON_ERROR_STOP 1
do $$
declare a jsonb; b jsonb; ta text; tb text; cid bigint; ma bigint; mb bigint; r jsonb; s jsonb; k record;
  d0 date := (now() at time zone 'Asia/Ulaanbaatar')::date;
begin
  a := tf_create('{"name":"Дараа","test":true}'); ta := a->>'token';
  -- Ганцаараа: сануулах хүн алга
  assert tf_nudge(json_build_object('token', ta))->>'why' = 'alone', 'alone';
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Лал')); tb := b->>'token';
  ma := tf_auth(ta); mb := tf_auth(tb);
  select couple_id into cid from tf_members where id = ma;

  s := tf_state(json_build_object('token', ta));
  assert (s->>'streak')::int = 0 and (s->>'best')::int = 0 and not (s->>'streak_today')::boolean, 'empty ' || s::text;

  -- Өчигдөр хүртэл 3 өдөр дараалан дуусгасан (хоёр дахь хариултын өдөр тоологдоно)
  insert into tf_answers (member_id, couple_id, pos, a, created_at) values
    (ma, cid, 100, 'x', ((d0 - 3)::text || ' 10:00')::timestamp at time zone 'Asia/Ulaanbaatar'),
    (mb, cid, 100, 'y', ((d0 - 3)::text || ' 21:00')::timestamp at time zone 'Asia/Ulaanbaatar'),
    (ma, cid, 101, 'x', ((d0 - 2)::text || ' 09:00')::timestamp at time zone 'Asia/Ulaanbaatar'),
    (mb, cid, 101, 'y', ((d0 - 2)::text || ' 09:30')::timestamp at time zone 'Asia/Ulaanbaatar'),
    (ma, cid, 102, 'x', ((d0 - 1)::text || ' 23:50')::timestamp at time zone 'Asia/Ulaanbaatar'),
    (mb, cid, 102, 'y', ((d0 - 1)::text || ' 23:55')::timestamp at time zone 'Asia/Ulaanbaatar');
  -- Ганц хүн хариулсан асуулт тоологдохгүй
  insert into tf_answers (member_id, couple_id, pos, a, created_at) values
    (ma, cid, 103, 'x', ((d0 - 6)::text || ' 12:00')::timestamp at time zone 'Asia/Ulaanbaatar');
  select * into k from tf_streak(cid);
  assert k.streak = 3 and k.best = 3 and not k.today, 'three through yesterday ' || k.streak || '/' || k.best;

  -- Өнөөдөр дуусгавал 4
  insert into tf_answers (member_id, couple_id, pos, a, created_at) values
    (ma, cid, 104, 'x', now() - interval '1 minute'), (mb, cid, 104, 'y', now());
  s := tf_state(json_build_object('token', tb));
  assert (s->>'streak')::int = 4 and (s->>'best')::int = 4 and (s->>'streak_today')::boolean, 'four today ' || s::text;

  -- Сүүлд дуусгасан нь 3 хоногийн өмнө: 0, хамгийн урт хэвээр
  update tf_answers set created_at = created_at - interval '3 days' where couple_id = cid;
  select * into k from tf_streak(cid);
  assert k.streak = 0 and k.best = 4 and not k.today, 'broken ' || k.streak || '/' || k.best;

  -- Тасарсны дараа (уржигдар хоосон) өчигдөр дахин эхэлсэн: 1, хамгийн урт 4
  insert into tf_answers (member_id, couple_id, pos, a, created_at) values
    (ma, cid, 105, 'x', now() - interval '1 day'), (mb, cid, 105, 'y', now() - interval '1 day');
  select * into k from tf_streak(cid);
  assert k.streak = 1 and k.best = 4, 'restart ' || k.streak || '/' || k.best;

  -- Сануулах: хайрт нь мэдэгдэлгүй бол nopush (цаг тэмдэглэхгүй)
  s := tf_state(json_build_object('token', ta));
  assert not (s->>'partner_push')::boolean and (s->>'nudge_in')::int = 0, 'state before nudge ' || s::text;
  assert tf_nudge(json_build_object('token', ta))->>'why' = 'nopush', 'nopush';
  assert (select nudged_at is null from tf_members where id = ma), 'nopush does not mark';
  assert tf_nudge('{"token":"nope"}')->>'why' = 'auth', 'auth';

  insert into tf_push (member_id, endpoint, p256dh, auth) values (mb, 'https://fcm.googleapis.com/fcm/send/STREAKTEST', repeat('A', 87), repeat('B', 22));
  r := tf_nudge(json_build_object('token', ta));
  assert (r->>'ok')::boolean, 'nudge ' || r::text;
  assert (select body from tf_push_queue where member_id = mb order by id desc limit 1) = 'Дараа чамайг хүлээж байна. Өнөөдрийн асуултад хариулаарай.', 'nudge body';
  r := tf_nudge(json_build_object('token', ta));
  assert r->>'why' = 'wait' and (r->>'minutes')::int between 239 and 240, 'wait ' || r::text;
  s := tf_state(json_build_object('token', ta));
  assert (s->>'partner_push')::boolean and (s->>'nudge_in')::int between 239 and 240, 'state after nudge ' || s::text;

  -- Хайрт нь хариулчихсан бол сануулахгүй
  update tf_members set nudged_at = null where id = ma;
  insert into tf_answers (member_id, couple_id, pos, a) select mb, cid, cur, 'хариулсан' from tf_couples where id = cid;
  assert tf_nudge(json_build_object('token', ta))->>'why' = 'done', 'partner done';
  raise notice 'STREAK TESTS PASSED';
end $$;

set role anon;
do $$ begin
  begin perform tf_streak(1); raise exception 'anon streak'; exception when insufficient_privilege then null; end;
  perform tf_nudge('{"token":"x"}');
  raise notice 'STREAK ANON BOUNDARY OK';
end $$;
reset role;
