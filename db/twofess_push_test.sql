-- Twofess мэдэгдлийн SQL-ийн тест (2026-12-08). Алдаа гарвал зогсоно, «ALL TESTS PASSED», «ANON BOUNDARY OK» гэж хэвлэнэ.
-- ⛔ Амьд DB дээр ЗӨВХӨН гүйлгээ дотор (бүх мэдэгдлийн тэмдэглэгээг түр тэглэдэг):
--   { echo 'begin;'; cat db/twofess_push_test.sql; echo 'rollback;'; } | ssh … 'cd /opt/games && docker compose exec -T db psql -U games -d games -q'
-- Түр локал Postgres дээр (anon, authenticated үүрэг үүсгээд) twofess.sql, twofess_questions.sql-ийн дараа шууд ажиллуулж болно.
\set ON_ERROR_STOP 1
do $$
declare a jsonb; b jsonb; ta text; tb text; inv text; r jsonb; n int; s jsonb; rows text; cid bigint;
  d0 date := (now() at time zone 'Asia/Ulaanbaatar')::date;
begin
  a := tf_create('{"name":"Учка","test":true}'); ta := a->>'token'; inv := a->>'invite';
  assert (a->>'ok')::boolean, 'create';
  -- Амьд DB-д өөр хүмүүсийн мөр байдаг: тоолол бүр ЗӨВХӨН энэ хосынх.
  select couple_id into cid from tf_members where token_hash = tf_hash(ta);

  -- буруу хаяг татгалзана (сервер дурын хаяг руу явуулахгүй)
  r := tf_push_save(json_build_object('token', ta, 'endpoint', 'https://evil.example.com/x', 'p256dh', repeat('A', 87), 'auth', repeat('B', 22)));
  assert r->>'why' = 'bad', 'evil endpoint ' || r::text;
  r := tf_push_save(json_build_object('token', ta, 'endpoint', 'http://fcm.googleapis.com/fcm/send/x', 'p256dh', repeat('A', 87), 'auth', repeat('B', 22)));
  assert r->>'why' = 'bad', 'http endpoint';
  r := tf_push_save(json_build_object('token', 'nope', 'hour', 20));
  assert r->>'why' = 'auth', 'auth';

  r := tf_push_save(json_build_object('token', ta, 'endpoint', 'https://fcm.googleapis.com/fcm/send/AAA', 'p256dh', repeat('A', 87), 'auth', repeat('B', 22), 'hour', 21));
  assert (r->>'ok')::boolean and (r->>'hour')::int = 21, 'save A ' || r::text;
  r := tf_push_save(json_build_object('token', ta, 'hour', 5));       -- хүрээнээс гадуур: өөрчлөгдөхгүй
  assert (r->>'hour')::int = 21, 'hour range';
  r := tf_push_save(json_build_object('token', ta, 'hour', 19));
  assert (r->>'hour')::int = 19, 'hour change';

  -- нэгдэхэд урьсан хүнд мэдэгдэл
  b := tf_join(json_build_object('invite', inv, 'name', 'Анужин')); tb := b->>'token';
  assert (b->>'ok')::boolean, 'join';
  select string_agg(body, ' / ' order by id) into rows from tf_push_queue where member_id in (select id from tf_members where couple_id = cid);
  assert rows = 'Анужин чамтай нэгдлээ. Өнөөдрийн асуулт хүлээж байна.', 'join queue: ' || coalesce(rows, 'null');

  -- A хариулна: B мэдэгдэл асаагаагүй тул дараалал нэмэгдэхгүй
  r := tf_answer(json_build_object('token', ta, 'pos', 0, 'a', 'нэг'));
  assert (r->>'ok')::boolean, 'answer A';
  select count(*) into n from tf_push_queue where member_id in (select id from tf_members where couple_id = cid); assert n = 1, 'no queue for B without push';

  r := tf_push_save(json_build_object('token', tb, 'endpoint', 'https://web.push.apple.com/QQQ', 'p256dh', repeat('C', 87), 'auth', repeat('D', 22)));
  assert (r->>'ok')::boolean, 'save B';

  -- B хариулна: A аль хэдийн хариулсан тул «нээгдлээ»
  r := tf_answer(json_build_object('token', tb, 'pos', 0, 'a', 'хоёр'));
  assert (r->>'ok')::boolean, 'answer B';
  select body into rows from tf_push_queue where member_id in (select id from tf_members where couple_id = cid) order by id desc limit 1;
  assert rows = 'Анужин хариуллаа. Хоёулангийн хариулт нээгдлээ.', 'answer queue: ' || rows;

  s := tf_state(json_build_object('token', ta));
  assert (s->>'hour')::int = 19 and (s->>'push')::boolean and s->>'theirs' = 'хоёр', 'state ' || s::text;

  -- өнөөдөр 19:30: хоёулаа хариулсан тул өдрийн мэдэгдэл явахгүй, гэхдээ тэмдэглэнэ
  update tf_members set daily_sent = null;
  select count(*) into n from tf_push_daily(((d0::text || ' 19:30')::timestamp at time zone 'Asia/Ulaanbaatar')) d
   where d.member_id in (select id from tf_members where couple_id = cid);
  assert n = 0, 'today done → none';
  select count(*) into n from tf_members where daily_sent = d0 and couple_id = cid; assert n = 2, 'marked today';

  -- маргааш 18:00: цаг болоогүй
  select count(*) into n from tf_push_daily((((d0 + 1)::text || ' 18:00')::timestamp at time zone 'Asia/Ulaanbaatar')) d
   where d.member_id in (select id from tf_members where couple_id = cid);
  assert n = 0, 'before hour';
  -- маргааш 19:05: шинэ асуулт руу урагшилж хоёуланд нь
  select count(*), min(body) into n, rows from tf_push_daily((((d0 + 1)::text || ' 19:05')::timestamp at time zone 'Asia/Ulaanbaatar')) d
   where d.member_id in (select id from tf_members where couple_id = cid);
  assert n = 2 and rows like 'Өнөөдрийн асуулт: %', 'tomorrow both ' || n;
  assert (select cur from tf_couples where id = cid) = 1, 'advanced to pos 1';
  select count(*) into n from tf_push_daily((((d0 + 1)::text || ' 21:00')::timestamp at time zone 'Asia/Ulaanbaatar')) d
   where d.member_id in (select id from tf_members where couple_id = cid);
  assert n = 0, 'no repeat same day';

  -- нөгөөдөр хэн ч хариулаагүй: дахин сануулна; A хариулсан бол зөвхөн B-д
  -- (tf_answer өнөөдрийн огноогоор ажилладаг тул хариултыг шууд оруулна)
  insert into tf_answers (member_id, couple_id, pos, a)
    select id, couple_id, 1, 'гурав' from tf_members where couple_id = cid and name = 'Учка';
  select count(*), min(m.name) into n, rows from tf_push_daily((((d0 + 2)::text || ' 19:00')::timestamp at time zone 'Asia/Ulaanbaatar')) d
    join tf_members m on m.id = d.member_id where m.couple_id = cid;
  assert n = 1 and rows = 'Анужин', 'only unanswered gets reminder ' || n || coalesce(rows, '');

  -- унтраах
  r := tf_push_off(json_build_object('token', tb, 'endpoint', 'https://web.push.apple.com/QQQ'));
  assert (r->>'ok')::boolean and not exists (select 1 from tf_push p join tf_members m on m.id = p.member_id where m.couple_id = cid and m.name = 'Анужин'), 'off';

  -- нэг утас өөр хост руу шилжвэл (ижил endpoint) шинэ хүнд очно, давхардахгүй
  r := tf_push_save(json_build_object('token', tb, 'endpoint', 'https://fcm.googleapis.com/fcm/send/AAA', 'p256dh', repeat('A', 87), 'auth', repeat('B', 22)));
  select count(*) into n from tf_push where endpoint = 'https://fcm.googleapis.com/fcm/send/AAA';
  assert n = 1 and (select m.name from tf_push p join tf_members m on m.id = p.member_id where endpoint = 'https://fcm.googleapis.com/fcm/send/AAA') = 'Анужин', 'endpoint moves';
  raise notice 'ALL TESTS PASSED';
end $$;

-- anon хилийн тест
set role anon;
do $$ begin
  begin perform 1 from tf_push; raise exception 'anon read tf_push'; exception when insufficient_privilege then null; end;
  begin perform 1 from tf_push_queue; raise exception 'anon read queue'; exception when insufficient_privilege then null; end;
  begin perform tf_push_daily(); raise exception 'anon daily'; exception when insufficient_privilege then null; end;
  begin perform tf_push_enqueue(1, 'x'); raise exception 'anon enqueue'; exception when insufficient_privilege then null; end;
  perform tf_push_save('{"token":"x"}');
  perform tf_push_off('{"token":"x"}');
  raise notice 'ANON BOUNDARY OK';
end $$;
reset role;
