-- Twofess имэйлээр нэвтрэх SQL-ийн тест (2026-12-08). Алдаа гарвал зогсоно, «EMAIL TESTS PASSED», «EMAIL ANON BOUNDARY OK» гэж хэвлэнэ.
-- ⛔ Амьд DB дээр ЗӨВХӨН гүйлгээ дотор (tf_config.mail-ийг түр асаадаг, тест хос үүсгэдэг):
--   { echo 'begin;'; cat db/twofess_email_test.sql; echo 'rollback;'; } | ssh … 'cd /opt/games && docker compose exec -T db psql -U games -d games -q'
-- Түр локал Postgres дээр (anon, authenticated үүрэг үүсгээд) twofess.sql, twofess_questions.sql-ийн дараа шууд ажиллуулж болно.
\set ON_ERROR_STOP 1
do $$
declare a jsonb; b jsonb; c jsonb; ta text; tb text; tc text; t2 text; r jsonb; s jsonb; n int; v_code text; i int;
  v_mail text := coalesce((select value from tf_config where key = 'mail'), 'off');
begin
  -- Унтраалттай үед юу ч хийхгүй
  update tf_config set value = 'off' where key = 'mail';
  a := tf_create('{"name":"Сараа","test":true}'); ta := a->>'token';
  assert (tf_info('{}')->>'mail')::boolean = false, 'info off';
  assert tf_email_start(json_build_object('token', ta, 'email', 'sara@example.com'))->>'why' = 'off', 'start off';
  assert tf_email_login('{"email":"sara@example.com"}')->>'why' = 'off', 'login off';
  assert (tf_state(json_build_object('token', ta))->>'mail')::boolean = false, 'state mail off';
  update tf_config set value = 'on' where key = 'mail';
  assert (tf_info('{}')->>'mail')::boolean, 'info on';

  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Бат')); tb := b->>'token';
  assert (b->>'ok')::boolean, 'join';

  -- Холбох
  assert tf_email_start(json_build_object('token', ta, 'email', 'sara@'))->>'why' = 'email', 'bad email';
  assert tf_email_start(json_build_object('token', 'nope', 'email', 'sara@example.com'))->>'why' = 'auth', 'auth';
  r := tf_email_start(json_build_object('token', ta, 'email', '  Sara.B@Example.COM '));
  assert (r->>'ok')::boolean and r->>'hint' = 's***@example.com', 'start ' || r::text;
  select code into v_code from tf_email_codes order by id desc limit 1;
  assert v_code ~ '^[0-9]{6}$', 'code format';
  assert (select email from tf_email_codes order by id desc limit 1) = 'sara.b@example.com', 'email normalized';
  assert not exists (select 1 from tf_email_codes where code_hash = v_code or email_hash like '%sara%'), 'no plain hash';

  r := tf_email_verify(json_build_object('token', ta, 'code', case when v_code = '000000' then '111111' else '000000' end));
  assert r->>'why' = 'code', 'wrong code ' || r::text;
  assert (select attempts from tf_email_codes order by id desc limit 1) = 1, 'attempt counted';
  r := tf_email_verify(json_build_object('token', ta, 'code', substr(v_code, 1, 3) || ' ' || substr(v_code, 4)));
  assert (r->>'ok')::boolean and r->>'email' = 's***@example.com', 'verify ' || r::text;
  assert (select email is null and code is null and email_keep is null from tf_email_codes order by id desc limit 1), 'plain wiped after use';
  assert (select email from tf_members where id = tf_auth(ta)) = 'sara.b@example.com', 'full email stored on link';
  s := tf_state(json_build_object('token', ta));
  assert s->>'email' = 's***@example.com' and (s->>'mail')::boolean, 'state email ' || s::text;
  assert tf_email_verify(json_build_object('token', ta, 'code', v_code))->>'why' = 'expired', 'used code';
  assert tf_email_start(json_build_object('token', ta, 'email', 'sara.b@example.com'))->>'why' = 'same', 'same';

  -- Бүртгэлгүй имэйл: бүртгүүлэх код явна (хүн нь хараахан байхгүй)
  assert (tf_email_login('{"email":"nobody@example.com"}')->>'ok')::boolean, 'unknown ok';
  assert (select member_id is null and email = 'nobody@example.com' from tf_email_codes order by id desc limit 1), 'signup code for new email';

  -- Нэвтрэх
  assert (tf_email_login('{"email":"SARA.B@example.com"}')->>'ok')::boolean, 'login start';
  select code into v_code from tf_email_codes where kind = 'login' order by id desc limit 1;
  assert tf_email_login_verify(json_build_object('email', 'sara.b@example.com', 'code', '12345'))->>'why' = 'code', 'short code';
  r := tf_email_login_verify(json_build_object('email', 'sara.b@example.com', 'code', v_code));
  assert (r->>'ok')::boolean and (r->>'token') ~ '^[a-f0-9]{64}$', 'login verify ' || r::text;
  t2 := r->>'token';
  assert t2 <> ta, 'new token';
  s := tf_state(json_build_object('token', t2));
  assert s->>'me' = 'Сараа' and s->>'partner' = 'Бат', 'state via new token ' || s::text;
  assert (tf_state(json_build_object('token', ta))->>'ok')::boolean, 'old token still valid';
  assert (tf_answer(json_build_object('token', t2, 'pos', 0, 'a', 'шинэ утаснаас'))->>'ok')::boolean, 'answer via new token';
  assert tf_state(json_build_object('token', ta))->>'mine' = 'шинэ утаснаас', 'same member';
  assert (tf_push_save(json_build_object('token', t2, 'hour', 20))->>'ok')::boolean, 'push_save via new token';
  assert tf_email_login_verify(json_build_object('email', 'sara.b@example.com', 'code', v_code))->>'why' = 'expired', 'login code reuse';

  -- 5 буруу оролдлогын дараа зөв код ч хүчингүй
  perform tf_email_login('{"email":"sara.b@example.com"}');
  select code into v_code from tf_email_codes where kind = 'login' order by id desc limit 1;
  for i in 1..5 loop
    r := tf_email_login_verify(json_build_object('email', 'sara.b@example.com', 'code', case when v_code = '999999' then '888888' else '999999' end));
    assert r->>'why' = 'code', 'wrong ' || i;
  end loop;
  assert tf_email_login_verify(json_build_object('email', 'sara.b@example.com', 'code', v_code))->>'why' = 'tries', 'tries';

  -- Хугацаа дууссан
  perform tf_email_login('{"email":"sara.b@example.com"}');
  select code into v_code from tf_email_codes where kind = 'login' order by id desc limit 1;
  update tf_email_codes set expires_at = now() - interval '1 minute' where id = (select max(id) from tf_email_codes);
  assert tf_email_login_verify(json_build_object('email', 'sara.b@example.com', 'code', v_code))->>'why' = 'expired', 'expired';

  -- Цагийн хязгаар: нэг имэйл рүү цагт 5 (одоо 4 код явсан)
  assert (tf_email_login('{"email":"sara.b@example.com"}')->>'ok')::boolean, 'fifth ok';
  assert tf_email_login('{"email":"sara.b@example.com"}')->>'why' = 'limit', 'sixth limit';

  -- Ижил имэйлийг Бат баталбал Сараагаас салж Батад очно. Сараагийн хүлээгдэж буй нэвтрэх код хүчингүй.
  select code into v_code from tf_email_codes where kind = 'login' order by id desc limit 1;
  update tf_email_codes set created_at = created_at - interval '2 hours';     -- хязгаарыг тойрох
  assert (tf_email_start(json_build_object('token', tb, 'email', 'sara.b@example.com'))->>'ok')::boolean, 'B start';
  assert (tf_email_verify(json_build_object('token', tb, 'code', (select code from tf_email_codes where kind = 'link' order by id desc limit 1)))->>'ok')::boolean, 'B verify';
  assert (select email_hash is null and email is null from tf_members where id = tf_auth(ta)), 'moved off A';
  assert (select email from tf_members where id = tf_auth(tb)) = 'sara.b@example.com', 'B full email';
  assert tf_state(json_build_object('token', tb))->>'email' = 's***@example.com', 'B has email';
  -- Кодыг имэйлийн эзэн л авдаг тул хүлээгдэж буй код ОДООГИЙН эзэн (Бат) рүү нэвтэрнэ.
  r := tf_email_login_verify(json_build_object('email', 'sara.b@example.com', 'code', v_code));
  assert (r->>'ok')::boolean and (r->>'existing')::boolean and tf_auth(r->>'token') = tf_auth(tb), 'pending code goes to current owner ' || r::text;

  -- Хүн бүрд хамгийн сүүлийн 8 нэвтэрсэн утас
  update tf_email_codes set created_at = created_at - interval '2 hours';
  for i in 1..10 loop
    perform tf_email_login('{"email":"sara.b@example.com"}');
    select code into v_code from tf_email_codes where kind = 'login' order by id desc limit 1;
    r := tf_email_login_verify(json_build_object('email', 'sara.b@example.com', 'code', v_code));
    assert (r->>'ok')::boolean, 'login loop ' || i || ' ' || r::text;
    update tf_email_codes set created_at = created_at - interval '2 hours';
  end loop;
  assert (select count(*) from tf_tokens where member_id = tf_auth(tb)) = 8, 'cap 8 tokens';
  assert (tf_state(json_build_object('token', r->>'token'))->>'ok')::boolean, 'newest token works';

  -- Бүртгүүлэх: шинэ имэйл → код → нэргүй бол 'new' (код хэвээр) → нэртэй → хос үүсч имэйл холбогдоно
  update tf_email_codes set created_at = created_at - interval '2 hours';
  assert (tf_email_login('{"email":"New.Person@Example.com"}')->>'ok')::boolean, 'signup start';
  select code into v_code from tf_email_codes where kind = 'login' order by id desc limit 1;
  r := tf_email_login_verify(json_build_object('email', 'new.person@example.com', 'code', v_code));
  assert r->>'why' = 'new', 'needs name ' || r::text;
  assert (select used_at is null and attempts = 1 from tf_email_codes order by id desc limit 1), 'code kept for name step (оролдлого бүр тоологдоно)';
  r := tf_email_login_verify(json_build_object('email', 'new.person@example.com', 'code', v_code, 'name', '  Номин  ', 'device', 'abc123xyz', 'src', 'direct'));
  assert (r->>'ok')::boolean and (r->>'created')::boolean, 'signup ' || r::text;
  s := tf_state(json_build_object('token', r->>'token'));
  assert s->>'me' = 'Номин' and s->>'email' = 'n***@example.com' and s->>'invite' ~ '^[a-z0-9]{8}$', 'signup state ' || s::text;
  assert (select device = 'abc123xyz' and src = 'direct' from tf_members where id = tf_auth(r->>'token')), 'metrics kept';
  assert (select email from tf_members where id = tf_auth(r->>'token')) = 'new.person@example.com', 'signup full email';
  assert tf_email_login_verify(json_build_object('email', 'new.person@example.com', 'code', v_code, 'name', 'x'))->>'why' = 'expired', 'signup code used';
  -- Хайрт нь урилгаар бүртгүүлнэ
  perform tf_email_login('{"email":"partner@example.com"}');
  select code into v_code from tf_email_codes where kind = 'login' order by id desc limit 1;
  r := tf_email_login_verify(json_build_object('email', 'partner@example.com', 'code', v_code, 'name', 'Тэмүүжин', 'invite', s->>'invite'));
  assert (r->>'ok')::boolean and (r->>'created')::boolean, 'partner signup ' || r::text;
  assert tf_state(json_build_object('token', r->>'token'))->>'partner' = 'Номин', 'joined same couple';
  -- Дүүрсэн урилга: код хэвээр үлдэж, урилгагүйгээр дахин дуудахад өөрийн хос үүснэ
  perform tf_email_login('{"email":"third@example.com"}');
  select code into v_code from tf_email_codes where kind = 'login' order by id desc limit 1;
  r := tf_email_login_verify(json_build_object('email', 'third@example.com', 'code', v_code, 'name', 'Гурав', 'invite', s->>'invite'));
  assert r->>'why' = 'full', 'full invite ' || r::text;
  r := tf_email_login_verify(json_build_object('email', 'third@example.com', 'code', v_code, 'name', 'Гурав'));
  assert (r->>'ok')::boolean and (r->>'created')::boolean, 'own couple after full invite ' || r::text;
  -- Бүртгэлтэй имэйл: нэр, урилгыг үл тоож өөрийн хосоо нээнэ. Өмнө хэшээр л холбосон хүний бүтэн хаяг нэвтрэхэд нөхөгдөнө.
  update tf_members set email = null where email_hash = tf_email_hash('new.person@example.com');
  perform tf_email_login('{"email":"new.person@example.com"}');
  select code into v_code from tf_email_codes where kind = 'login' order by id desc limit 1;
  r := tf_email_login_verify(json_build_object('email', 'new.person@example.com', 'code', v_code, 'name', 'Өөр', 'invite', 'zzzzzzzz'));
  assert (r->>'ok')::boolean and (r->>'existing')::boolean and tf_state(json_build_object('token', r->>'token'))->>'me' = 'Номин', 'existing login ' || r::text;
  assert (select email from tf_members where id = tf_auth(r->>'token')) = 'new.person@example.com', 'login backfills full email';

  -- Нэг хүн цагт 5 холбох код

  c := tf_create('{"name":"Гэрэл","test":true}'); tc := c->>'token';
  for i in 1..5 loop
    assert (tf_email_start(json_build_object('token', tc, 'email', 'g' || i || '@example.com'))->>'ok')::boolean, 'link ' || i;
  end loop;
  assert tf_email_start(json_build_object('token', tc, 'email', 'g6@example.com'))->>'why' = 'limit', 'member limit';

  -- Өдрийн нийт дээд тоо
  update tf_email_codes set created_at = created_at - interval '2 hours';
  update tf_config set value = (select count(*)::text from tf_email_codes where created_at > now() - interval '24 hours') where key = 'mail_day';
  assert tf_email_start(json_build_object('token', tc, 'email', 'g7@example.com'))->>'why' = 'busy', 'daily budget';

  update tf_config set value = v_mail where key = 'mail';
  update tf_config set value = '90' where key = 'mail_day';
  raise notice 'EMAIL TESTS PASSED';
end $$;

set role anon;
do $$ begin
  begin perform 1 from tf_config; raise exception 'anon read config'; exception when insufficient_privilege then null; end;
  begin perform 1 from tf_tokens; raise exception 'anon read tokens'; exception when insufficient_privilege then null; end;
  begin perform email from tf_members; raise exception 'anon read member email'; exception when insufficient_privilege then null; end;
  begin perform 1 from tf_email_codes; raise exception 'anon read codes'; exception when insufficient_privilege then null; end;
  begin perform tf_auth('x'); raise exception 'anon tf_auth'; exception when insufficient_privilege then null; end;
  begin perform tf_email_hash('x'); raise exception 'anon email_hash'; exception when insufficient_privilege then null; end;
  begin perform tf_code_issue('link', 1, 'a@b.cd', ''); raise exception 'anon issue'; exception when insufficient_privilege then null; end;
  perform tf_info('{}');
  perform tf_email_start('{"token":"x"}');
  perform tf_email_verify('{"token":"x"}');
  perform tf_email_login('{}');
  perform tf_email_login_verify('{}');
  raise notice 'EMAIL ANON BOUNDARY OK';
end $$;
reset role;
