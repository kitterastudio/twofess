-- Twofess «Тоглох, хамтдаа» SQL-ийн тест (2026-12-08): сэтгэл хөдлөл, сэтгэгдэл, багц, «Хайртаа таа», хайрын хэлний тест,
-- болзооны санаа, ой, дараалсан өдрийн хамгаалалт, бүртгэл устгах. Алдаа гарвал зогсоно, «PLAY TESTS PASSED» гэж хэвлэнэ.
-- ⛔ Амьд DB дээр ЗӨВХӨН гүйлгээ дотор (тест хос үүсгэдэг):
--   { echo 'begin;'; cat db/twofess_play_test.sql; echo 'rollback;'; } | ssh … 'cd /opt/games && docker compose exec -T db psql -U games -d games -q'
-- twofess.sql, twofess_questions.sql, twofess_packs.sql, twofess_quiz.sql-ийн дараа ажиллуулна.
\set ON_ERROR_STOP 1
do $$
declare a jsonb; b jsonb; ta text; tb text; cid bigint; ma bigint; mb bigint; r jsonb; s jsonb; k record; i int;
  d0 date := (now() at time zone 'Asia/Ulaanbaatar')::date; c0 int; v_pack text; v_n int;
begin
  a := tf_create('{"name":"Тоглох","test":true}'); ta := a->>'token';
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Наадам')); tb := b->>'token';
  ma := tf_auth(ta); mb := tf_auth(tb);
  select couple_id into cid from tf_members where id = ma;
  insert into tf_push (member_id, endpoint, p256dh, auth) values
    (ma, 'https://fcm.googleapis.com/test-a-' || ma, repeat('A', 60), repeat('B', 20)),
    (mb, 'https://fcm.googleapis.com/test-b-' || mb, repeat('A', 60), repeat('B', 20));

  -- ── Сэтгэл хөдлөл, сэтгэгдэл: зөвхөн хоёулаа хариулсны дараа ──
  s := tf_state(json_build_object('token', ta));
  assert tf_react(json_build_object('token', ta, 'k', s->>'k', 'e', '❤️'))->>'why' = 'closed', 'react before answers';
  perform tf_answer(json_build_object('token', ta, 'pos', 0, 'a', 'Миний хариулт'));
  assert tf_comment(json_build_object('token', ta, 'k', 'd0', 'b', 'сайн'))->>'why' = 'closed', 'comment half';
  perform tf_answer(json_build_object('token', tb, 'pos', 0, 'a', 'Түүний хариулт'));
  assert tf_react(json_build_object('token', ta, 'k', 'd0', 'e', '💩'))->>'why' = 'bad', 'bad emoji';
  assert tf_react(json_build_object('token', ta, 'k', 'd99', 'e', '❤️'))->>'why' = 'closed', 'other pos';
  assert (tf_react(json_build_object('token', ta, 'k', 'd0', 'e', '❤️'))->>'ok')::boolean, 'react ok';
  assert (tf_react(json_build_object('token', ta, 'k', 'd0', 'e', '😂'))->>'ok')::boolean, 'react change';
  assert (select count(*) from tf_reacts where member_id = ma) = 1, 'one react per q';
  assert tf_comment(json_build_object('token', tb, 'k', 'd0', 'b', repeat('x', 301)))->>'why' = 'len', 'comment len';
  assert (tf_comment(json_build_object('token', tb, 'k', 'd0', 'b', 'Хаха, үнэн'))->>'ok')::boolean, 'comment ok';
  s := tf_state(json_build_object('token', ta));
  assert s->'x'->>'r_me' = '😂' and s->'x'->>'r_them' is null and s->'x'->'c'->0->>'b' = 'Хаха, үнэн'
     and not (s->'x'->'c'->0->>'me')::boolean, 'state extra ' || (s->'x')::text;
  s := tf_state(json_build_object('token', tb));
  assert s->'x'->>'r_them' = '😂' and (s->'x'->'c'->0->>'me')::boolean, 'partner sees';
  -- Мэдэгдэлд сэтгэгдлийн бичвэр ОРОХГҮЙ, 2 минутад нэг (сэтгэл хөдлөлөө солиход дахин явахгүй)
  assert (select count(*) from tf_push_queue where member_id = mb and body like '%дарлаа%') = 1, 'react push once';
  assert not exists (select 1 from tf_push_queue where body like '%Хаха%'), 'no comment text in push';
  r := tf_react(json_build_object('token', ta, 'k', 'd0', 'e', ''));
  assert (r->>'ok')::boolean and not exists (select 1 from tf_reacts where member_id = ma), 'react remove';
  -- Түүх рүү шилжсэн асуулт ч сэтгэл хөдлөлөө хадгална
  update tf_couples set done_day = d0 - 1 where id = cid;
  s := tf_state(json_build_object('token', ta));
  assert (s->>'pos')::int = 1 and s->'history'->0->'x'->'c'->0->>'b' = 'Хаха, үнэн', 'history extra';

  -- ── Багц ──
  select id into v_pack from tf_packs order by sort limit 1;
  r := tf_pack(json_build_object('token', ta, 'pack', v_pack));
  assert (r->>'ok')::boolean and jsonb_array_length(r->'qs') >= 10, 'pack list';
  assert tf_pack(json_build_object('token', ta, 'pack', 'nope'))->>'why' = 'gone', 'pack gone';
  assert tf_pack_answer(json_build_object('token', ta, 'pack', v_pack, 'n', 999, 'a', 'x'))->>'why' = 'gone', 'pack q gone';
  assert (tf_pack_answer(json_build_object('token', ta, 'pack', v_pack, 'n', 2, 'a', 'Миний'))->>'ok')::boolean, 'pack ans';
  assert tf_pack_answer(json_build_object('token', ta, 'pack', v_pack, 'n', 2, 'a', 'Дахин'))->>'why' = 'done', 'pack twice';
  s := tf_state(json_build_object('token', tb));
  assert (s->'todo'->>'pack')::int = 1, 'todo pack ' || (s->'todo')::text;
  r := tf_pack(json_build_object('token', tb, 'pack', v_pack));
  assert (r->'qs'->2->>'theirs_done')::boolean and r->'qs'->2->>'theirs' is null, 'pack hidden until answer';
  perform tf_pack_answer(json_build_object('token', tb, 'pack', v_pack, 'n', 2, 'a', 'Түүний'));
  r := tf_pack(json_build_object('token', tb, 'pack', v_pack));
  assert r->'qs'->2->>'theirs' = 'Миний' and r->'qs'->2->'x' is not null, 'pack reveal';
  assert (tf_react(json_build_object('token', tb, 'k', 'p' || v_pack || '.2', 'e', '🔥'))->>'ok')::boolean, 'pack react';
  r := tf_more(json_build_object('token', ta));
  assert (select (x->>'both')::int from jsonb_array_elements(r->'packs') x where x->>'id' = v_pack) = 1, 'pack both count';

  -- ── «Хайртаа таа»: өдөрт 5 ──
  r := tf_more(json_build_object('token', ta));
  assert (r->'quiz'->>'left')::int = 5 and (r->'quiz'->'next'->>'n')::int = 0, 'quiz start ' || (r->'quiz')::text;
  assert tf_quiz_answer(json_build_object('token', ta, 'n', 0, 'self', 9, 'guess', 0))->>'why' = 'bad', 'quiz bad opt';
  for i in 0..4 loop
    assert (tf_quiz_answer(json_build_object('token', ta, 'n', i, 'self', 0, 'guess', 1))->>'ok')::boolean, 'quiz a ' || i;
  end loop;
  assert tf_quiz_answer(json_build_object('token', ta, 'n', 5, 'self', 0, 'guess', 0))->>'why' = 'day', 'quiz day cap';
  assert tf_quiz_answer(json_build_object('token', ta, 'n', 0, 'self', 0, 'guess', 0))->>'why' = 'done', 'quiz twice';
  -- Хайрт нь: хүлээж буй асуулт эхэнд
  r := tf_more(json_build_object('token', tb));
  assert (r->'quiz'->>'wait')::int = 5 and (r->'quiz'->'next'->>'n')::int = 0, 'quiz partner next';
  s := tf_state(json_build_object('token', tb));
  assert (s->'todo'->>'quiz')::int = 5, 'todo quiz';
  -- n=0: Б нь өөрөө 1, А-г 0 гэж таана (зөв). А нь Б-г 1 гэж таасан (зөв). n=1: Б нь 0, А-г 1 гэж таана (буруу)
  perform tf_quiz_answer(json_build_object('token', tb, 'n', 0, 'self', 1, 'guess', 0));
  perform tf_quiz_answer(json_build_object('token', tb, 'n', 1, 'self', 0, 'guess', 1));
  r := tf_more(json_build_object('token', ta));
  assert (r->'quiz'->>'n')::int = 2 and (r->'quiz'->>'me')::int = 1 and (r->'quiz'->>'them')::int = 1, 'quiz score ' || (r->'quiz')::text;
  assert jsonb_array_length(r->'quiz'->'res') = 2, 'quiz results';

  -- ── Хайрын хэлний тест ──
  assert not (tf_love(json_build_object('token', ta))->>'mine')::boolean, 'love none';
  assert tf_test_fit(json_build_object('token', ta, 'fit', 1))->>'why' = 'none', 'fit before test';
  assert tf_test_guess(json_build_object('token', ta, 'guess', 1))->>'why' = 'none', 'guess before test';
  assert tf_test_save(json_build_object('token', ta, 'test', 'love', 'ans', '[0,1]'::jsonb))->>'why' = 'bad', 'test len';
  assert tf_test_save(json_build_object('token', ta, 'test', 'love', 'ans', '[0,1,2,0,1,0,1,0,1,0,1,0,1,0,1]'::jsonb))->>'why' = 'bad', 'test value';
  assert (tf_test_save(json_build_object('token', ta, 'test', 'love', 'ans', '[0,1,0,1,0,1,0,1,0,1,0,1,0,1,0]'::jsonb))->>'ok')::boolean, 'test save';
  r := tf_more(json_build_object('token', tb));
  assert (r->'test'->>'theirs_done')::boolean and r->'test'->'theirs' = 'null'::jsonb, 'test hidden until own ' || (r->'test')::text;
  perform tf_test_save(json_build_object('token', tb, 'test', 'love', 'ans', '[1,1,1,1,1,1,1,1,1,1,1,1,1,1,1]'::jsonb));
  r := tf_more(json_build_object('token', tb));
  assert jsonb_array_length(r->'test'->'theirs') = 15, 'test reveal';
  -- 30 сонголттой шинэ тест: дахин бөглөхөд өмнөх нь prev-д үлдэнэ, хайртад prev очихгүй
  assert tf_test_save(json_build_object('token', ta, 'test', 'love', 'ans', (select jsonb_agg(0) from generate_series(1, 20))))->>'why' = 'bad', 'test len 20';
  assert (tf_test_save(json_build_object('token', ta, 'test', 'love', 'ans', (select jsonb_agg(g % 2) from generate_series(1, 30) g)))->>'ok')::boolean, 'test save 30';
  r := tf_more(json_build_object('token', ta));
  assert jsonb_array_length(r->'test'->'mine') = 30 and jsonb_array_length(r->'test'->'prev') = 15
         and r->'test'->>'prev_at' is not null and r->'test'->>'mine_at' is not null, 'test prev ' || (r->'test')::text;
  r := tf_more(json_build_object('token', tb));
  assert jsonb_array_length(r->'test'->'theirs') = 30 and r->'test'->'prev' = 'null'::jsonb, 'partner sees 30, own prev only';
  -- Дүн таарсан эсэх, хайртын хэлийг таах (tf_love, tf_test_fit, tf_test_guess)
  r := tf_love(json_build_object('token', ta));
  assert (r->>'mine')::boolean and jsonb_array_length(r->'theirs') = 15 and r->'fit' = 'null'::jsonb and r->'guess' = 'null'::jsonb, 'love info ' || r::text;
  assert tf_test_fit(json_build_object('token', ta, 'fit', 5))->>'why' = 'bad', 'fit bad';
  assert (tf_test_fit(json_build_object('token', ta, 'fit', 1))->>'ok')::boolean, 'fit';
  assert tf_test_guess(json_build_object('token', ta, 'guess', 9))->>'why' = 'bad', 'guess bad';
  c0 := (select count(*) from tf_notes where member_id = mb and go = 'test');
  assert (tf_test_guess(json_build_object('token', ta, 'guess', 2))->>'ok')::boolean, 'guess';
  perform tf_test_guess(json_build_object('token', ta, 'guess', 3));
  assert (select count(*) from tf_notes where member_id = mb and go = 'test') = c0 + 1, 'guess note once';
  r := tf_love(json_build_object('token', tb));
  assert (r->>'their_guess')::int = 3 and r->'fit' = 'null'::jsonb and jsonb_array_length(r->'theirs') = 30, 'partner sees guess ' || r::text;
  r := tf_love(json_build_object('token', ta));
  assert (r->>'fit')::int = 1 and (r->>'guess')::int = 3, 'own fit, guess';
  perform tf_test_save(json_build_object('token', ta, 'test', 'love', 'ans', (select jsonb_agg(1) from generate_series(1, 30))));
  r := tf_love(json_build_object('token', ta));
  assert r->'fit' = 'null'::jsonb and (r->>'guess')::int = 3, 'retake clears fit, keeps guess ' || r::text;

  -- ── Болзооны санаа: хоёулаа сонговол тохирно, хайртынх нууц ──
  assert tf_date(json_build_object('token', ta, 'idea', 0, 'want', true))->>'why' = 'bad', 'date bad';
  c0 := (select count(*) from tf_push_queue where member_id = mb and body like '%болзооны санаа сонголоо%');
  assert not (tf_date(json_build_object('token', ta, 'idea', 7, 'want', true))->>'match')::boolean, 'date one';
  -- Анхны сонголтод хайртад нь мэдэгдэл, 6 цагт нэг л удаа
  assert (select count(*) from tf_push_queue where member_id = mb and body like '%болзооны санаа сонголоо%') = c0 + 1, 'date pick push';
  perform tf_date(json_build_object('token', ta, 'idea', 8, 'want', true));
  assert (select count(*) from tf_push_queue where member_id = mb and body like '%болзооны санаа сонголоо%') = c0 + 1, 'date pick push once';
  perform tf_date(json_build_object('token', ta, 'idea', 8, 'want', false));
  r := tf_more(json_build_object('token', tb));
  assert (r->'dates'->>'theirs')::int = 1 and jsonb_array_length(r->'dates'->'match') = 0, 'date hidden';
  c0 := (select count(*) from tf_push_queue where member_id = ma and body like '%болзооны%');
  assert (tf_date(json_build_object('token', tb, 'idea', 7, 'want', true))->>'match')::boolean, 'date match';
  assert (select count(*) from tf_push_queue where member_id = ma and body like '%болзооны%') = c0 + 1, 'date match push';
  perform tf_date_done(json_build_object('token', ta, 'idea', 7, 'done', true));
  r := tf_more(json_build_object('token', tb));
  assert r->'dates'->'done' = '[7]'::jsonb and r->'dates'->'match' = '[7]'::jsonb, 'date done';

  -- ── Ой ──
  assert tf_anniv(json_build_object('token', ta, 'day', '2099-01-01'))->>'why' = 'bad', 'anniv future';
  assert tf_anniv(json_build_object('token', ta, 'day', '2023-02-30'))->>'why' = 'bad', 'anniv invalid';
  assert tf_anniv(json_build_object('token', ta, 'day', '2023-02-14'))->>'anniv' = '2023-02-14', 'anniv set';
  assert tf_state(json_build_object('token', tb))->>'anniv' = '2023-02-14', 'anniv state';

  -- ── Дараалсан өдрийн хамгаалалт ──
  delete from tf_answers where couple_id = cid;
  -- 7 өдөр дараалан (d0-9 … d0-3) → 1 хамгаалалт, d0-2 алгассан, d0-1 дуусгасан → хамгаалалт зарцуулагдана, дараалал 8
  for i in 3..9 loop
    insert into tf_answers (member_id, couple_id, pos, a, created_at) values
      (ma, cid, 200 + i, 'x', ((d0 - i)::text || ' 10:00')::timestamp at time zone 'Asia/Ulaanbaatar'),
      (mb, cid, 200 + i, 'y', ((d0 - i)::text || ' 11:00')::timestamp at time zone 'Asia/Ulaanbaatar');
  end loop;
  select * into k from tf_streak(cid);
  assert k.streak = 0 and k.best = 7, 'gap of two days breaks without coverage ' || k.streak;
  insert into tf_answers (member_id, couple_id, pos, a, created_at) values
    (ma, cid, 300, 'x', ((d0 - 1)::text || ' 10:00')::timestamp at time zone 'Asia/Ulaanbaatar'),
    (mb, cid, 300, 'y', ((d0 - 1)::text || ' 11:00')::timestamp at time zone 'Asia/Ulaanbaatar');
  select * into k from tf_streak(cid);
  assert k.streak = 8 and k.freezes = 0 and k.saved, 'freeze used ' || k.streak || '/' || k.freezes;
  -- Хамгаалалтгүй байхад нэг өдөр алгасвал тасарна
  delete from tf_answers where couple_id = cid and pos = 300;
  insert into tf_answers (member_id, couple_id, pos, a, created_at) values
    (ma, cid, 300, 'x', ((d0 - 2)::text || ' 10:00')::timestamp at time zone 'Asia/Ulaanbaatar'),
    (mb, cid, 300, 'y', ((d0 - 2)::text || ' 11:00')::timestamp at time zone 'Asia/Ulaanbaatar');
  -- d0-9…d0-2 = 8 өдөр, хамгаалалт 1, өчигдөр алгассан → pending (өнөөдөр хариулбал үргэлжилнэ)
  select * into k from tf_streak(cid);
  assert k.streak = 8 and k.pending and k.freezes = 1, 'pending ' || k.streak || '/' || k.pending;
  -- Хамгаалалтгүй хос: 3 өдөр, өчигдөр алгассан → 0
  delete from tf_answers where couple_id = cid;
  for i in 2..4 loop
    insert into tf_answers (member_id, couple_id, pos, a, created_at) values
      (ma, cid, 400 + i, 'x', ((d0 - i)::text || ' 10:00')::timestamp at time zone 'Asia/Ulaanbaatar'),
      (mb, cid, 400 + i, 'y', ((d0 - i)::text || ' 11:00')::timestamp at time zone 'Asia/Ulaanbaatar');
  end loop;
  select * into k from tf_streak(cid);
  assert k.streak = 0 and not k.pending and k.best = 3, 'no freeze breaks';

  -- ── Бүртгэл устгах: шинэ хүснэгтүүдээс ч устана ──
  assert (tf_delete_account(json_build_object('token', ta))->>'ok')::boolean, 'delete a';
  assert not exists (select 1 from tf_quiz_a where member_id = ma) and not exists (select 1 from tf_pack_a where member_id = ma)
     and not exists (select 1 from tf_test_a where member_id = ma) and not exists (select 1 from tf_dates where member_id = ma)
     and not exists (select 1 from tf_comments where member_id = ma), 'a gone';
  assert exists (select 1 from tf_quiz_a where member_id = mb), 'b stays';
  assert (tf_delete_account(json_build_object('token', tb))->>'ok')::boolean, 'delete b';
  assert not exists (select 1 from tf_couples where id = cid) and not exists (select 1 from tf_dates_done where couple_id = cid), 'couple gone';

  -- Хос дууссан бол бүх тоглоом хаалттай
  a := tf_create('{"name":"Дуусах","test":true}'); ta := a->>'token';
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Хос')); tb := b->>'token';
  perform tf_end(json_build_object('token', ta));
  assert tf_more(json_build_object('token', tb))->>'why' = 'ended' and tf_quiz_answer(json_build_object('token', tb, 'n', 0, 'self', 0, 'guess', 0))->>'why' = 'ended'
     and tf_date(json_build_object('token', tb, 'idea', 1, 'want', true))->>'why' = 'ended', 'ended closes';

  raise notice 'PLAY TESTS PASSED';
end $$;

set role anon;
do $$ begin
  perform tf_love('{"token":"x"}');
  perform tf_test_fit('{"token":"x","fit":1}');
  perform tf_test_guess('{"token":"x","guess":1}');
  begin perform 1 from tf_test_a limit 1; raise exception 'anon test_a'; exception when insufficient_privilege then null; end;
  raise notice 'LOVE ANON BOUNDARY OK';
end $$;
reset role;
