-- Twofess «Миний бүртгэл» SQL-ийн тест (2026-12-08): нэр солих, гарах, бүртгэл устгах. «ACCOUNT TESTS PASSED» гэж хэвлэнэ.
-- ⛔ Амьд DB дээр ЗӨВХӨН гүйлгээ дотор (тест хос үүсгэж, устгадаг):
--   { echo 'begin;'; cat db/twofess_account_test.sql; echo 'rollback;'; } | ssh … 'cd /opt/games && docker compose exec -T db psql -U games -d games -q'
-- Түр локал Postgres дээр (anon, authenticated үүрэг үүсгээд) twofess.sql, twofess_questions.sql-ийн дараа шууд ажиллуулж болно.
\set ON_ERROR_STOP 1
do $$
declare a jsonb; b jsonb; ta text; tb text; t2 text; r jsonb; s jsonb; ma bigint; mb bigint; cid bigint; v_code text;
  v_mail text := coalesce((select value from tf_config where key = 'mail'), 'off'); old_ma bigint; c2 bigint;
begin
  update tf_config set value = 'on' where key = 'mail';
  a := tf_create('{"name":"Тэргүүн","test":true}'); ta := a->>'token';
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Дэд')); tb := b->>'token';
  ma := tf_auth(ta); mb := tf_auth(tb);
  select couple_id into cid from tf_members where id = ma;

  -- Хосын мэдээлэл
  insert into tf_answers (member_id, couple_id, pos, a) values (ma, cid, 0, 'а'), (mb, cid, 0, 'б'), (ma, cid, 1, 'в');
  s := tf_state(json_build_object('token', ta));
  assert (s->>'answered')::int = 1 and s->>'since' = to_char((now() at time zone 'Asia/Ulaanbaatar')::date, 'YYYY-MM-DD'), 'stats ' || s::text;

  -- Нэр солих
  assert tf_rename(json_build_object('token', ta, 'name', '   '))->>'why' = 'name', 'empty name';
  assert tf_rename('{"token":"nope","name":"x"}')->>'why' = 'auth', 'rename auth';
  r := tf_rename(json_build_object('token', ta, 'name', '  Шинэ  нэр '));
  assert (r->>'ok')::boolean and r->>'name' = 'Шинэ нэр', 'rename ' || r::text;
  assert tf_state(json_build_object('token', tb))->>'partner' = 'Шинэ нэр', 'partner sees new name';

  -- Гарах: имэйлээр нэвтэрсэн утасны токен хүчингүй болж, анхны токен хэвээр
  update tf_members set email_hash = tf_email_hash('acc@example.com'), email_hint = 'a***@example.com' where id = ma;
  perform tf_email_login('{"email":"acc@example.com"}');
  select code into v_code from tf_email_codes where kind = 'login' order by id desc limit 1;
  t2 := tf_email_login_verify(json_build_object('email', 'acc@example.com', 'code', v_code))->>'token';
  insert into tf_push (member_id, endpoint, p256dh, auth) values (ma, 'https://fcm.googleapis.com/fcm/send/ACCTEST', repeat('A', 87), repeat('B', 22));
  assert (tf_logout(json_build_object('token', t2, 'endpoint', 'https://fcm.googleapis.com/fcm/send/ACCTEST'))->>'ok')::boolean, 'logout';
  assert tf_state(json_build_object('token', t2))->>'why' = 'auth', 'logged out token dead';
  assert (tf_state(json_build_object('token', ta))->>'ok')::boolean, 'original token alive';
  assert not exists (select 1 from tf_push where endpoint = 'https://fcm.googleapis.com/fcm/send/ACCTEST'), 'push removed';
  assert (tf_logout('{"token":"nope"}')->>'ok')::boolean, 'logout unknown ok';

  -- Бүртгэл устгах: Дэд устгавал Тэргүүний хос дуусч, шинэ хос эхлүүлнэ
  insert into tf_push (member_id, endpoint, p256dh, auth) values (mb, 'https://fcm.googleapis.com/fcm/send/ACCB', repeat('A', 87), repeat('B', 22));
  perform tf_push_enqueue(mb, 'туршилт');
  assert (tf_delete_account(json_build_object('token', tb))->>'ok')::boolean, 'delete B';
  assert not exists (select 1 from tf_members where id = mb), 'B row gone';
  assert not exists (select 1 from tf_answers where member_id = mb), 'B answers gone';
  assert not exists (select 1 from tf_push where member_id = mb) and not exists (select 1 from tf_push_queue where member_id = mb), 'B push gone';
  assert tf_state(json_build_object('token', tb))->>'why' = 'auth', 'B token dead';
  -- Үлдсэн хүний хос дуусна: хуучин урилгаар шинэ хүн нэгдэж хуучин хосын хариултыг өвлөхгүй, мэдэгдэл авна
  s := tf_state(json_build_object('token', ta));
  assert (s->>'ended')::boolean and not (s->>'ended_me')::boolean and s->>'partner' is null and s->>'invite' is null
         and s->'history' is null and s->>'mine' is null, 'A ended after B deleted ' || s::text;
  assert tf_join(json_build_object('invite', a->>'invite', 'name', 'Гуравдагч'))->>'why' = 'gone', 'old invite closed';
  assert tf_delete_account('{"token":"nope"}')->>'why' = 'auth', 'delete auth';
  -- Шинэ хос эхлүүлбэл шинэ урилга, хуучин хариулт харагдахгүй
  r := tf_restart(json_build_object('token', ta));
  assert (r->>'ok')::boolean and r->>'invite' <> a->>'invite', 'restart after partner deleted ' || r::text;
  s := tf_state(json_build_object('token', ta));
  assert s->>'mine' is null and jsonb_array_length(s->'history') = 0, 'fresh ' || s::text;

  -- Хуучин хос дуусгаад шинэ хос эхлүүлсэн хүн (moved_to гинж): бүх мөр, хоёр хос хамт устана
  b := tf_join(json_build_object('invite', r->>'invite', 'name', 'Гурав')); tb := b->>'token';
  cid := (select couple_id from tf_members where id = tf_auth(tb));
  assert (tf_end(json_build_object('token', ta))->>'ok')::boolean, 'end';
  r := tf_restart(json_build_object('token', ta));
  assert (r->>'ok')::boolean, 'restart ' || r::text;
  old_ma := tf_auth(ta);
  select couple_id into c2 from tf_members where id = old_ma;
  assert (tf_delete_account(json_build_object('token', ta))->>'ok')::boolean, 'delete chain';
  assert not exists (select 1 from tf_members where id in (old_ma, ma)), 'all chain rows gone';
  assert not exists (select 1 from tf_couples where id = c2), 'empty new couple gone';
  assert exists (select 1 from tf_couples where id = cid) and exists (select 1 from tf_members where id = tf_auth(tb)), 'partner keeps old couple';
  assert not exists (select 1 from tf_answers where member_id = old_ma), 'old answers gone';
  -- Сүүлийн хүн устгавал хос ч устана
  assert (tf_delete_account(json_build_object('token', tb))->>'ok')::boolean, 'delete last';
  assert not exists (select 1 from tf_couples where id = cid), 'couple gone';

  update tf_config set value = v_mail where key = 'mail';
  raise notice 'ACCOUNT TESTS PASSED';
end $$;

set role anon;
do $$ begin
  perform tf_rename('{"token":"x","name":"y"}');
  perform tf_logout('{"token":"x"}');
  perform tf_delete_account('{"token":"x"}');
  raise notice 'ACCOUNT ANON BOUNDARY OK';
end $$;
reset role;
