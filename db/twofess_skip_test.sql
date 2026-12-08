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

  -- Алгассан асуулт түүхэнд орохгүй
  assert (tf_answer(json_build_object('token', ta, 'pos', 1, 'a', 'миний'))->>'ok')::boolean, 'answer';
  s := tf_state(json_build_object('token', ta));
  assert jsonb_array_length(s->'history') = 0 and s->>'theirs' = 'хариулт', 'skipped not in history ' || s::text;

  -- Дууссан хос солихгүй
  perform tf_end(json_build_object('token', ta));
  assert tf_skip(json_build_object('token', tb, 'pos', 1))->>'why' = 'ended', 'ended';
  raise notice 'SKIP TESTS PASSED';
end $$;

set role anon;
do $$ begin
  assert tf_skip('{"token":"x","pos":0}')->>'why' = 'auth', 'anon skip auth';
  raise notice 'SKIP ANON BOUNDARY OK';
end $$;
reset role;
