-- Twofess «Өөр асуулт» (tf_skip) тест (2026-12-08). Алдаа гарвал зогсоно, «SKIP TESTS PASSED», «SKIP ANON BOUNDARY OK» гэж хэвлэнэ.
-- ⛔ Амьд DB дээр ЗӨВХӨН гүйлгээ дотор (тест хос үүсгэдэг):
--   { echo 'begin;'; cat db/twofess_skip_test.sql; echo 'rollback;'; } | ssh … 'cd /opt/games && docker compose exec -T db psql -U games -d games -q'
\set ON_ERROR_STOP 1
do $$
declare a jsonb; b jsonb; ta text; tb text; s jsonb; q0 text; cid bigint;
begin
  a := tf_create('{"name":"Ариун","test":true}'); ta := a->>'token';
  s := tf_state(json_build_object('token', ta));
  assert (s->>'skip_ok')::boolean and (s->>'pos')::int = 0, 'skip_ok at start ' || s::text;
  q0 := s->>'q';
  select couple_id into cid from tf_members where id = tf_auth(ta);

  -- Ганцаараа ч сольж болно; хуучин асуулт буруу pos-оор солигдохгүй
  assert tf_skip(json_build_object('token', ta, 'pos', 5))->>'why' = 'late', 'wrong pos';
  assert (tf_skip(json_build_object('token', ta, 'pos', 0))->>'ok')::boolean, 'skip ok';
  s := tf_state(json_build_object('token', ta));
  assert (s->>'pos')::int = 1 and s->>'q' <> q0 and not (s->>'skip_ok')::boolean, 'moved to next ' || s::text;
  -- Өдөрт нэг удаа
  assert tf_skip(json_build_object('token', ta, 'pos', 1))->>'why' = 'skipped', 'once a day';

  -- Маргааш дахин сольж болно, гэхдээ хайрт нь хариулсан бол болохгүй
  update tf_couples set skip_day = tf_today() - 1 where id = cid;
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Билгүүн')); tb := b->>'token';
  assert (tf_answer(json_build_object('token', tb, 'pos', 1, 'a', 'хариулт'))->>'ok')::boolean, 'partner answers';
  assert tf_skip(json_build_object('token', ta, 'pos', 1))->>'why' = 'answered', 'partner answered blocks';
  s := tf_state(json_build_object('token', ta));
  assert (s->>'pos')::int = 1 and (s->>'theirs_done')::boolean, 'still same q ' || s::text;

  -- Хариулт засах: хайрт нь хариулсан бол болохгүй
  assert (tf_answer(json_build_object('token', ta, 'pos', 1, 'a', 'миний'))->>'ok')::boolean, 'answer';
  assert tf_answer_edit(json_build_object('token', ta, 'pos', 1, 'a', 'засвар'))->>'why' = 'theirs', 'no edit after partner';
  s := tf_state(json_build_object('token', ta));
  assert jsonb_array_length(s->'history') = 0 and s->>'theirs' = 'хариулт', 'skipped not in history ' || s::text;

  -- Дууссан хос солихгүй
  perform tf_end(json_build_object('token', ta));
  assert tf_skip(json_build_object('token', tb, 'pos', 1))->>'why' = 'ended', 'ended';
  -- Хайрт нь хариулаагүй бол засна
  a := tf_create('{"name":"Засагч","test":true}');
  assert tf_answer_edit(json_build_object('token', a->>'token', 'pos', 0, 'a', 'x'))->>'why' = 'none', 'edit none';
  assert (tf_answer(json_build_object('token', a->>'token', 'pos', 0, 'a', 'анх'))->>'ok')::boolean, 'answer 2';
  assert tf_answer_edit(json_build_object('token', a->>'token', 'pos', 0, 'a', '  '))->>'why' = 'len', 'edit len';
  assert (tf_answer_edit(json_build_object('token', a->>'token', 'pos', 0, 'a', 'зассан'))->>'ok')::boolean, 'edit ok';
  assert tf_state(json_build_object('token', a->>'token'))->>'mine' = 'зассан', 'edited';
  raise notice 'SKIP TESTS PASSED';
end $$;

-- Бүх асуулт дууссан хосын дараалал тасрахгүй (шинэ асуулт нэмэгдэтэл)
do $$
declare a jsonb; b jsonb; ma bigint; mb bigint; cid bigint; v_last int := (select count(*) - 1 from tf_questions); sk record;
begin
  a := tf_create('{"name":"Сүүлч","test":true}');
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Төгсгөл'));
  ma := tf_auth(a->>'token'); mb := tf_auth(b->>'token');
  select couple_id into cid from tf_members where id = ma;
  update tf_couples set cur = v_last, done_day = tf_today() - 3 where id = cid;
  insert into tf_answers (member_id, couple_id, pos, a, created_at)
    values (ma, cid, v_last, 'x', now() - interval '3 days'), (mb, cid, v_last, 'y', now() - interval '3 days');
  select * into sk from tf_streak(cid);
  assert sk.streak = 1, 'last question keeps streak ' || sk.streak;
  raise notice 'LAST QUESTION STREAK OK';
end $$;

set role anon;
do $$ begin
  assert tf_skip('{"token":"x","pos":0}')->>'why' = 'auth', 'anon skip auth';
  assert tf_answer_edit('{"token":"x","pos":0,"a":"y"}')->>'why' = 'auth', 'anon edit auth';
  raise notice 'SKIP ANON BOUNDARY OK';
end $$;
reset role;
