-- Twofess хосоо дуусгах, шинэ хос эхлүүлэх SQL-ийн тест (2026-12-08). Алдаа гарвал зогсоно, «END TESTS PASSED»,
-- «END ANON BOUNDARY OK» гэж хэвлэнэ.
-- ⛔ Амьд DB дээр ЗӨВХӨН гүйлгээ дотор (тест хос үүсгэдэг, tf_config.mail-ийг түр асаадаг):
--   { echo 'begin;'; cat db/twofess_end_test.sql; echo 'rollback;'; } | ssh … 'cd /opt/games && docker compose exec -T db psql -U games -d games -q'
-- Түр локал Postgres дээр (anon, authenticated үүрэг үүсгээд) twofess.sql, twofess_questions.sql-ийн дараа шууд ажиллуулж болно.
\set ON_ERROR_STOP 1
do $$
declare a jsonb; b jsonb; c jsonb; ta text; tb text; tc text; t2 text; ma bigint; mb bigint; ma2 bigint; cid bigint; cid2 bigint;
  r jsonb; s jsonb; v_code text; v_inv text; n int;
begin
  a := tf_create('{"name":"Сүрэн","test":true}'); ta := a->>'token';
  -- Ганцаараа бол дуусгах зүйл алга
  assert tf_end(json_build_object('token', ta))->>'why' = 'alone', 'alone end';
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Тэмүүлэн')); tb := b->>'token';
  ma := tf_auth(ta); mb := tf_auth(tb);
  select couple_id into cid from tf_members where id = ma;
  update tf_members set email_hash = tf_email_hash('suren@example.com'), email_hint = 's***@example.com',
                        email = 'suren@example.com' where id = ma;
  insert into tf_push (member_id, endpoint, p256dh, auth)
    values (ma, 'https://fcm.googleapis.com/x-end-test', repeat('k', 60), repeat('a', 20)),
           (mb, 'https://fcm.googleapis.com/y-end-test', repeat('k', 60), repeat('a', 20));
  assert (tf_answer(json_build_object('token', ta, 'pos', 0, 'a', 'Сүрэнгийн хариулт'))->>'ok')::boolean, 'answer a';
  assert (tf_answer(json_build_object('token', tb, 'pos', 0, 'a', 'Тэмүүлэнгийн хариулт'))->>'ok')::boolean, 'answer b';

  -- Идэвхтэй хосоос шууд шинэ хос эхлүүлэхгүй (эхлээд дуусгана)
  assert tf_restart(json_build_object('token', ta))->>'why' = 'active', 'restart needs end';

  -- Дуусгах: хоёулаа хариулт харахаа болино, хайрт нь мэдэгдэл авна
  assert (tf_end(json_build_object('token', ta))->>'ok')::boolean, 'end';
  assert (tf_end(json_build_object('token', tb))->>'ok')::boolean, 'end twice ok';
  assert (select ended_by = ma from tf_couples where id = cid), 'ended_by stays first';
  assert (select body from tf_push_queue where member_id = mb order by id desc limit 1)
         = 'Сүрэн хосоо дуусгалаа. Хүсвэл шинэ хос эхлүүлж болно.', 'partner notified';
  s := tf_state(json_build_object('token', ta));
  assert (s->>'ended')::boolean and (s->>'ended_me')::boolean and s->>'partner' = 'Тэмүүлэн', 'a ended ' || s::text;
  assert s->'history' is null and s->'q' is null and s->'mine' is null and s->'theirs' is null, 'no answers after end ' || s::text;
  s := tf_state(json_build_object('token', tb));
  assert (s->>'ended')::boolean and not (s->>'ended_me')::boolean and s->>'partner' = 'Сүрэн', 'b ended ' || s::text;
  assert tf_answer(json_build_object('token', tb, 'pos', 1, 'a', 'x'))->>'why' = 'ended', 'no answer after end';
  assert tf_nudge(json_build_object('token', tb))->>'why' = 'ended', 'no nudge after end';
  assert tf_join(json_build_object('invite', a->>'invite', 'name', 'Гуравдагч'))->>'why' = 'gone', 'ended invite gone';
  -- Өдөр бүрийн асуулт дууссан хост очихгүй
  update tf_members set notify_hour = 6, daily_sent = null where id in (ma, mb);
  assert not exists (select 1 from tf_push_daily(now() + interval '1 day') d where d.member_id in (ma, mb)), 'no daily after end';
  -- Хариулт устаагүй
  assert (select count(*) from tf_answers where couple_id = cid) = 2, 'answers kept';

  -- Сүрэн шинэ хос үүсгэнэ: токен хэвээр, шинэ мөр, имэйл ба мэдэгдэл шилжинэ
  r := tf_restart(json_build_object('token', ta));
  assert (r->>'ok')::boolean and r->>'invite' ~ '^[a-z0-9]{8}$', 'restart create ' || r::text;
  v_inv := r->>'invite';
  ma2 := tf_auth(ta);
  assert ma2 <> ma and (select moved_to from tf_members where id = ma) = ma2, 'new member row';
  select couple_id into cid2 from tf_members where id = ma2;
  assert cid2 <> cid and (select is_test from tf_couples where id = cid2), 'new couple, test flag kept';
  assert (select name = 'Сүрэн' and email = 'suren@example.com' and email_hint = 's***@example.com' from tf_members where id = ma2), 'identity moved';
  assert (select email is null and email_hash is null from tf_members where id = ma), 'old row email cleared';
  assert (select member_id from tf_push where endpoint = 'https://fcm.googleapis.com/x-end-test') = ma2, 'push moved';
  s := tf_state(json_build_object('token', ta));
  assert not coalesce((s->>'ended')::boolean, false) and s->>'invite' = v_inv and s->>'partner' is null
         and (s->>'pos')::int = 0 and s->>'mine' is null and jsonb_array_length(s->'history') = 0, 'fresh couple ' || s::text;
  assert tf_restart(json_build_object('token', ta, 'invite', v_inv))->>'why' = 'own', 'own invite';

  -- Имэйлээр нэвтэрвэл шинэ хос нээгдэнэ (хуучин биш)
  update tf_config set value = 'on' where key = 'mail';
  update tf_email_codes set created_at = created_at - interval '2 hours';
  perform tf_email_login('{"email":"suren@example.com"}');
  select code into v_code from tf_email_codes where kind = 'login' order by id desc limit 1;
  r := tf_email_login_verify(json_build_object('email', 'suren@example.com', 'code', v_code));
  assert (r->>'ok')::boolean and (r->>'existing')::boolean and tf_auth(r->>'token') = ma2, 'email login opens new couple ' || r::text;

  -- Тэмүүлэн Сүрэнгийн шинэ урилгаар нэгдэнэ (дахин хос болж болно)
  r := tf_restart(json_build_object('token', tb, 'invite', v_inv));
  assert (r->>'ok')::boolean and (r->>'joined')::boolean, 'restart join ' || r::text;
  assert (select couple_id from tf_members where id = tf_auth(tb)) = cid2, 'joined new couple';
  assert (select body from tf_push_queue where member_id = ma2 order by id desc limit 1)
         = 'Тэмүүлэн чамтай нэгдлээ. Өнөөдрийн асуулт хүлээж байна.', 'joiner notified';
  s := tf_state(json_build_object('token', ta));
  assert s->>'partner' = 'Тэмүүлэн' and jsonb_array_length(s->'history') = 0 and s->>'invite' is null, 'old answers stay hidden ' || s::text;
  assert (tf_answer(json_build_object('token', ta, 'pos', 0, 'a', 'шинэ хосын хариулт'))->>'ok')::boolean, 'answer pos 0 again in new couple';

  -- Дүүрсэн хос руу нэгдэхгүй
  c := tf_create('{"name":"Гэрэл","test":true}'); tc := c->>'token';
  assert tf_restart(json_build_object('token', tc, 'invite', v_inv))->>'why' = 'full', 'full';
  assert tf_restart(json_build_object('token', tc, 'invite', 'zzzzzzzz'))->>'why' = 'gone', 'gone';
  -- Ганцаараа хүлээж байсан хүн өөр урилгаар нэгдвэл хуучин урилга хаагдана
  a := tf_create('{"name":"Ганц","test":true}');
  r := tf_restart(json_build_object('token', tc, 'invite', a->>'invite'));
  assert (r->>'ok')::boolean and (r->>'joined')::boolean, 'alone joins other invite ' || r::text;
  assert tf_join(json_build_object('invite', c->>'invite', 'name', 'x'))->>'why' = 'gone', 'abandoned invite closed';
  assert tf_state(json_build_object('token', tc))->>'partner' = 'Ганц', 'alone now paired';
  raise notice 'END TESTS PASSED';
end $$;

set role anon;
do $$ begin
  assert tf_end('{"token":"x"}')->>'why' = 'auth', 'anon end auth';
  assert tf_restart('{"token":"x"}')->>'why' = 'auth', 'anon restart auth';
  begin perform 1 from tf_couples; raise exception 'anon read couples'; exception when insufficient_privilege then null; end;
  raise notice 'END ANON BOUNDARY OK';
end $$;
reset role;
