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

-- «Энэ удаа өнжье» (аудит 2026-12-09): хайртынх нээгдэхгүй, сэтгэгдэл/медиа хаалттай, өдөр дуусна
do $$
declare a jsonb; b jsonb; ta text; tb text; s jsonb; ma bigint; mb bigint; cid bigint; v_media bigint;
begin
  a := tf_create('{"name":"Өнжигч","test":true}'); ta := a->>'token';
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Хариулагч')); tb := b->>'token';
  ma := tf_auth(ta); mb := tf_auth(tb);
  select couple_id into cid from tf_members where id = ma;
  insert into tf_media (member_id, couple_id, kind, mime, data) values (mb, cid, 'photo', 'image/jpeg', decode(repeat('ff', 200), 'hex')) returning id into v_media;
  assert (tf_answer(json_build_object('token', tb, 'pos', 0, 'a', 'Нууц хариулт', 'media', v_media))->>'ok')::boolean, 'b answers';
  assert (tf_answer(json_build_object('token', ta, 'pos', 0, 'pass', true))->>'ok')::boolean, 'a passes';
  s := tf_state(json_build_object('token', ta));
  assert (s->>'mine_pass')::boolean and s->'theirs' = 'null'::jsonb and s->'theirs_media' = 'null'::jsonb and s->'x' = 'null'::jsonb, 'pass hides theirs ' || s::text;
  assert position('Нууц хариулт' in s::text) = 0, 'no partner text leaks';
  s := tf_state(json_build_object('token', tb));
  assert s->>'theirs' = '🙈 Өнжсөн' and (s->>'theirs_pass')::boolean and s->'x' = 'null'::jsonb, 'partner sees pass ' || s::text;
  assert (select done_day is not null from tf_couples where id = cid), 'pass completes the day';
  assert tf_react(json_build_object('token', tb, 'k', 'd0', 'e', '❤️'))->>'why' = 'closed', 'no reacts on pass';
  assert tf_comment(json_build_object('token', ta, 'k', 'd0', 'b', 'x'))->>'why' = 'closed', 'no comments on pass';
  assert tf_media_get(json_build_object('token', ta, 'id', v_media))->>'why' = 'gone', 'passer cannot open partner media';
  assert tf_answer_edit(json_build_object('token', ta, 'pos', 0, 'a', 'одоо бичье'))->>'why' in ('none', 'theirs'), 'cannot edit pass';
  assert exists (select 1 from tf_notes where member_id = mb and body = 'Өнжигч өнөөдрийн асуултыг өнжлөө.'), 'partner told without reason';
  -- Түүхэнд ч нээгдэхгүй
  update tf_couples set cur = 1, done_day = null, cur_day = tf_today() where id = cid;
  s := tf_state(json_build_object('token', ta));
  assert s->'history'->0->'theirs' = 'null'::jsonb and (s->'history'->0->>'pass')::boolean and s->'history'->0->'x' = 'null'::jsonb, 'history hides ' || s::text;
  raise notice 'PASS (ONJIH) OK';
end $$;

-- Өмнөх асуултууд 30-аар (аудит 2026-12-09): tf_state сүүлийн 30, tf_history цаашхыг
do $$
declare a jsonb; b jsonb; ta text; ma bigint; mb bigint; cid bigint; s jsonb; r jsonb; i int;
begin
  a := tf_create('{"name":"Түүх","test":true}'); ta := a->>'token';
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Хуудас'));
  ma := tf_auth(ta); mb := tf_auth(b->>'token');
  select couple_id into cid from tf_members where id = ma;
  for i in 0..34 loop
    insert into tf_answers (member_id, couple_id, pos, a) values (ma, cid, i, 'м' || i), (mb, cid, i, 'х' || i);
  end loop;
  update tf_couples set cur = 35, done_day = null, cur_day = tf_today() where id = cid;
  s := tf_state(json_build_object('token', ta));
  assert jsonb_array_length(s->'history') = 30 and (s->'history'->0->>'pos')::int = 34 and (s->'history'->29->>'pos')::int = 5
         and (s->>'hist_more')::boolean, 'state last 30 ' || (s->>'hist_more');
  r := tf_history(json_build_object('token', ta, 'before', 5));
  assert (r->>'ok')::boolean and jsonb_array_length(r->'items') = 5 and (r->'items'->0->>'pos')::int = 4
         and r->'items'->0->>'theirs' = 'х4' and not (r->>'more')::boolean, 'history page ' || r::text;
  r := tf_history(json_build_object('token', ta, 'before', 999));
  assert (r->'items'->0->>'pos')::int = 34, 'before clamps to cur';
  assert tf_history('{"token":"x","before":3}')->>'why' = 'auth', 'history auth';
  update tf_couples set cur = 3 where id = cid;
  s := tf_state(json_build_object('token', ta));
  assert jsonb_array_length(s->'history') = 3 and not (s->>'hist_more')::boolean, 'short history no more';
  perform tf_end(json_build_object('token', ta));
  assert tf_history(json_build_object('token', ta))->>'why' = 'ended', 'ended history';
  raise notice 'HISTORY PAGES OK';
end $$;

set role anon;
do $$ begin
  assert tf_skip('{"token":"x","pos":0}')->>'why' = 'auth', 'anon skip auth';
  assert tf_answer_edit('{"token":"x","pos":0,"a":"y"}')->>'why' = 'auth', 'anon edit auth';
  assert tf_history('{"token":"x"}')->>'why' = 'auth', 'anon history auth';
  begin perform tf_hist_rows(1, 1, 2, 10, 5); raise exception 'anon hist_rows'; exception when insufficient_privilege then null; end;
  raise notice 'SKIP ANON BOUNDARY OK';
end $$;
reset role;
