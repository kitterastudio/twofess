-- Twofess Google-ээр нэвтрэх SQL-ийн тест (2026-12-08). «GOOGLE TESTS PASSED» гэж хэвлэнэ.
-- Google-ийн шалгалтыг (push ажилтан) tf_social мөрийг шууд 'ok' болгож орлуулна.
-- ⛔ Амьд DB дээр ЗӨВХӨН гүйлгээ дотор (тест хос үүсгэж, устгадаг, google_client-ыг түр солино):
--   { echo 'begin;'; cat db/twofess_google_test.sql; echo 'rollback;'; } | ssh … 'cd /opt/games && docker compose exec -T db psql -U games -d games -q'
\set ON_ERROR_STOP 1
do $$
declare r jsonb; s jsonb; a jsonb; t1 text; t2 text; m1 bigint; m2 bigint; v_id bigint; v_key text; n text := repeat('n', 20);
  v_client text := coalesce((select value from tf_config where key = 'google_client'), '');
  v_cred text := 'aaa.bbb.ccc';
begin
  -- Унтраалттай
  update tf_config set value = '' where key = 'google_client';
  assert tf_info('{}')->>'google' = '', 'info off';
  assert tf_social_start(json_build_object('provider', 'google', 'cred', v_cred, 'nonce', n))->>'why' = 'off', 'off';
  update tf_config set value = 'test-client.apps.googleusercontent.com' where key = 'google_client';
  assert tf_info('{}')->>'google' = 'test-client.apps.googleusercontent.com', 'info on';

  -- Буруу оролт
  assert tf_social_start(json_build_object('provider', 'facebook', 'cred', v_cred, 'nonce', n))->>'why' = 'bad', 'provider';
  assert tf_social_start(json_build_object('provider', 'google', 'cred', 'nope', 'nonce', n))->>'why' = 'bad', 'cred';
  assert tf_social_start(json_build_object('provider', 'google', 'cred', v_cred, 'nonce', 'x'))->>'why' = 'bad', 'nonce';

  -- 1. Шинэ хүн
  r := tf_social_start(json_build_object('provider', 'google', 'cred', v_cred, 'nonce', n));
  assert (r->>'ok')::boolean and (r->>'key') ~ '^[a-f0-9]{64}$', 'start ' || r::text;
  v_id := (r->>'id')::bigint; v_key := r->>'key';
  assert (select cred from tf_social where id = v_id) = v_cred, 'cred stored for worker';
  assert tf_social_finish(json_build_object('id', v_id, 'key', v_key))->>'why' = 'wait', 'wait';
  assert tf_social_finish(json_build_object('id', v_id, 'key', repeat('0', 64)))->>'why' = 'gone', 'wrong key';
  update tf_social set status = 'ok', cred = null, subject = 'gtest-1', email = 'gtest1@example.com', name = '  Сараа  ',
         checked_at = now() where id = v_id;
  r := tf_social_finish(json_build_object('id', v_id, 'key', v_key, 'device', 'devtest1', 'src', 'direct'));
  assert (r->>'ok')::boolean and (r->>'created')::boolean, 'created ' || r::text;
  t1 := r->>'token'; m1 := tf_auth(t1);
  s := tf_state(json_build_object('token', t1));
  assert s->>'me' = 'Сараа' and s->>'invite' ~ '^[a-z0-9]{8}$' and s->>'email' = 'g***@example.com', 'state ' || s::text;
  assert (select email from tf_members where id = m1) = 'gtest1@example.com', 'email saved';
  assert exists (select 1 from tf_identities where provider = 'google' and subject = 'gtest-1' and member_id = m1), 'identity';
  assert (select status = 'used' and email is null and name is null and subject is null from tf_social where id = v_id), 'row cleared';
  assert tf_social_finish(json_build_object('id', v_id, 'key', v_key))->>'why' = 'gone', 'reuse';

  -- 2. Дахин нэвтрэх: ижил Google бүртгэл = ижил хүн, шинэ токен
  r := tf_social_start(json_build_object('provider', 'google', 'cred', v_cred, 'nonce', n));
  update tf_social set status = 'ok', cred = null, subject = 'gtest-1', email = 'gtest1@example.com', name = 'Сараа', checked_at = now()
   where id = (r->>'id')::bigint;
  r := tf_social_finish(json_build_object('id', r->>'id', 'key', r->>'key'));
  assert (r->>'ok')::boolean and (r->>'existing')::boolean and r->>'token' <> t1 and tf_auth(r->>'token') = m1, 'again ' || r::text;

  -- 3. Имэйлээр бүртгүүлсэн хүн Google-ээр орвол ТЭР хүн (шинэ бүртгэл үүсэхгүй)
  a := tf_create('{"name":"Имэйлтэй","test":true}'); m2 := tf_auth(a->>'token');
  update tf_members set email_hash = tf_email_hash('gtest2@example.com'), email_hint = 'g***@example.com', email = 'gtest2@example.com' where id = m2;
  r := tf_social_start(json_build_object('provider', 'google', 'cred', v_cred, 'nonce', n));
  update tf_social set status = 'ok', cred = null, subject = 'gtest-2', email = 'gtest2@example.com', name = 'Өөр нэр', checked_at = now()
   where id = (r->>'id')::bigint;
  r := tf_social_finish(json_build_object('id', r->>'id', 'key', r->>'key'));
  assert (r->>'existing')::boolean and tf_auth(r->>'token') = m2, 'email match ' || r::text;
  assert (select name from tf_members where id = m2) = 'Имэйлтэй', 'name kept';
  assert exists (select 1 from tf_identities where subject = 'gtest-2' and member_id = m2), 'linked';

  -- Баталгаажаагүй имэйл (worker null өгнө) холбохгүй: шинэ хүн
  r := tf_social_start(json_build_object('provider', 'google', 'cred', v_cred, 'nonce', n));
  update tf_social set status = 'ok', cred = null, subject = 'gtest-3', email = null, name = 'Бат', checked_at = now()
   where id = (r->>'id')::bigint;
  r := tf_social_finish(json_build_object('id', r->>'id', 'key', r->>'key', 'invite', tf_state(json_build_object('token', t1))->>'invite'));
  assert (r->>'created')::boolean, 'join ' || r::text;
  t2 := r->>'token';
  -- 4. Урилгаар нэгдсэн
  assert tf_state(json_build_object('token', t2))->>'partner' = 'Сараа' and tf_state(json_build_object('token', t1))->>'partner' = 'Бат', 'joined';
  assert (select email from tf_members where id = tf_auth(t2)) is null, 'no unverified email';

  -- 5. Дүүрсэн урилга: 'full', мөр хэрэглэгдээгүй хэвээр → урилгагүйгээр өөрийн хос
  r := tf_social_start(json_build_object('provider', 'google', 'cred', v_cred, 'nonce', n));
  update tf_social set status = 'ok', cred = null, subject = 'gtest-4', email = null, name = 'Гурав', checked_at = now()
   where id = (r->>'id')::bigint;
  s := tf_social_finish(json_build_object('id', r->>'id', 'key', r->>'key', 'invite', (select invite from tf_couples where id = (select couple_id from tf_members where id = m1))));
  assert s->>'why' = 'full', 'full ' || s::text;
  s := tf_social_finish(json_build_object('id', r->>'id', 'key', r->>'key'));
  assert (s->>'created')::boolean and tf_state(json_build_object('token', s->>'token'))->>'partner' is null, 'own couple ' || s::text;

  -- 6. Хосоо дуусгаад шинэ хос эхлүүлсэн хүн (moved_to): Google-ээр орвол ШИНЭ мөр рүү
  perform tf_end(json_build_object('token', t1));
  perform tf_restart(json_build_object('token', t1));
  assert tf_auth(t1) <> m1, 'moved';
  r := tf_social_start(json_build_object('provider', 'google', 'cred', v_cred, 'nonce', n));
  update tf_social set status = 'ok', cred = null, subject = 'gtest-1', email = 'gtest1@example.com', name = 'Сараа', checked_at = now()
   where id = (r->>'id')::bigint;
  r := tf_social_finish(json_build_object('id', r->>'id', 'key', r->>'key'));
  assert (r->>'existing')::boolean and tf_auth(r->>'token') = tf_auth(t1), 'chain ' || r::text;

  -- 7. Татгалзсан, хугацаа хэтэрсэн
  r := tf_social_start(json_build_object('provider', 'google', 'cred', v_cred, 'nonce', n));
  update tf_social set status = 'bad', cred = null, err = 'aud', checked_at = now() where id = (r->>'id')::bigint;
  assert tf_social_finish(json_build_object('id', r->>'id', 'key', r->>'key'))->>'why' = 'bad', 'bad';
  r := tf_social_start(json_build_object('provider', 'google', 'cred', v_cred, 'nonce', n));
  update tf_social set created_at = now() - interval '1 minute' where id = (r->>'id')::bigint;
  assert tf_social_finish(json_build_object('id', r->>'id', 'key', r->>'key'))->>'why' = 'net', 'timeout';
  assert (select cred is null and status = 'bad' from tf_social where id = (r->>'id')::bigint), 'timeout cleared';
  r := tf_social_start(json_build_object('provider', 'google', 'cred', v_cred, 'nonce', n));
  update tf_social set status = 'ok', cred = null, subject = 'gtest-9', checked_at = now() - interval '20 minutes' where id = (r->>'id')::bigint;
  assert tf_social_finish(json_build_object('id', r->>'id', 'key', r->>'key'))->>'why' = 'gone', 'stale';

  -- 8. Бүртгэл устгавал Google-ийн холбоос ч устана (дахин орвол шинэ хүн)
  assert (tf_delete_account(json_build_object('token', t1))->>'ok')::boolean, 'delete';
  assert not exists (select 1 from tf_identities where subject = 'gtest-1'), 'identity gone';

  update tf_config set value = v_client where key = 'google_client';
  raise notice 'GOOGLE TESTS PASSED';
end $$;

set role anon;
do $$ begin
  perform tf_social_start('{"provider":"google"}');
  perform tf_social_finish('{"id":1,"key":"x"}');
  begin perform 1 from tf_identities limit 1; raise exception 'anon identities'; exception when insufficient_privilege then null; end;
  begin perform 1 from tf_social limit 1; raise exception 'anon social'; exception when insufficient_privilege then null; end;
  raise notice 'GOOGLE ANON BOUNDARY OK';
end $$;
reset role;
