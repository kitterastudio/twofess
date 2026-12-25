-- Twofess «Хэн нь илүү?», 7 хоногийн даалгавар, зөвлөмж, хувийн зураг, live шүүлтийн тест (2026-12-10).
-- Алдаа гарвал зогсоно, «PLAY2 TESTS PASSED» гэж хэвлэнэ.
-- ⛔ Амьд DB дээр ЗӨВХӨН гүйлгээ дотор (тест хос үүсгэдэг):
--   { echo 'begin;'; cat db/twofess_play2_test.sql; echo 'rollback;'; } | ssh … 'cd /opt/games && docker compose exec -T db psql -U games -d games -q'
\set ON_ERROR_STOP 1
do $$
declare a jsonb; b jsonb; c jsonb; ta text; tb text; tc text; cid bigint; ma bigint; mb bigint; r jsonb; s jsonb; i int; v_n int; v_n2 int;
  img text := 'data:image/jpeg;base64,' || repeat('QUJD', 100);
begin
  -- Туршилтын агуулга (зөвхөн энэ гүйлгээнд): нэг нь live, нэг нь live биш.
  insert into tf_who_q (n, q, live) values (9000, 'Хэн нь илүү эрт босдог вэ?', true), (9001, 'Хэн нь илүү удаан унтдаг вэ?', false)
    on conflict (n) do nothing;
  insert into tf_week_ch (n, e, t, b, live) values (9000, '🍳', 'Хамт өглөөний цай', 'Энэ долоо хоногт нэг өглөө хамт цай уу.', false),
    (9001, '🚶', 'Хамт алхах', 'Энэ долоо хоногт хамт гадуур алх.', false) on conflict (n) do nothing;
  insert into tf_tips (n, topic, t, b, live) values (9000, 'Ярилцах', 'Сонсох', 'Хайртаа ярихад утсаа тавиад сонс.', false) on conflict (n) do nothing;
  insert into tf_packs (id, title, descr, emoji, sort, live) values ('zz_test', 'Тест багц', 'тест', '🧪', 99, false) on conflict (id) do nothing;
  insert into tf_pack_q (pack, n, q) values ('zz_test', 0, 'Тест асуулт байна уу?') on conflict do nothing;

  -- ── Энгийн (is_test биш) хос: live биш агуулга ХАРАГДАХГҮЙ ──
  c := tf_create('{"name":"Энгийн"}'); tc := c->>'token';
  r := tf_more(json_build_object('token', tc));
  assert (r->>'ok')::boolean, 'more ok ' || r::text;
  assert not exists (select 1 from jsonb_array_elements(r->'packs') x where x->>'id' = 'zz_test'), 'hidden pack visible';
  assert tf_pack(json_build_object('token', tc, 'pack', 'zz_test'))->>'why' = 'gone', 'hidden pack open';
  assert tf_who_answer(json_build_object('token', tc, 'n', 9001, 'pick', 0))->>'why' = 'gone', 'hidden who answer';
  assert not exists (select 1 from jsonb_array_elements((tf_tips(json_build_object('token', tc)))->'tips') x where (x->>'n')::int = 9000), 'hidden tip';
  assert (r->'week'->>'cur') is null or ((r->'week'->'cur'->>'n')::int < 9000), 'hidden week ch';

  -- ── Туршилтын хос: бүгд харагдана ──
  a := tf_create('{"name":"Тоглогч","test":true}'); ta := a->>'token';
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Хань')); tb := b->>'token';
  ma := tf_auth(ta); mb := tf_auth(tb);
  select couple_id into cid from tf_members where id = ma;
  r := tf_more(json_build_object('token', ta));
  assert exists (select 1 from jsonb_array_elements(r->'packs') x where x->>'id' = 'zz_test'), 'test pack visible';
  assert (tf_pack(json_build_object('token', ta, 'pack', 'zz_test'))->>'ok')::boolean, 'test pack open';
  -- Зөвлөмж өдөр бүр нэгээр нээгдэнэ: эхний өдөр ЗӨВХӨН эхнийх, маргаашийнх ирэхгүй.
  r := tf_tips(json_build_object('token', ta));
  select count(*) into i from tf_tips;
  assert (r->>'total')::int = i and jsonb_array_length(r->'tips') = 1, 'tips day0 ' || (r->>'total') || ' ' || jsonb_array_length(r->'tips');
  assert (r->>'today')::int = (r->'tips'->0->>'n')::int and (r->>'today')::int = (select min(n) from tf_tips), 'tips day0 today';
  -- 3 хоногийн өмнө үүссэн хос: 4 нээгдсэн, өнөөдрийнх = 4 дэх, түүнээс цааших нь ирэхгүй.
  update tf_couples set created_at = now() - interval '3 days' where id = cid;
  r := tf_tips(json_build_object('token', ta));
  assert jsonb_array_length(r->'tips') = 4, 'tips day3 count ' || jsonb_array_length(r->'tips');
  assert (r->>'today')::int = (r->'tips'->3->>'n')::int, 'tips day3 today';
  assert (r->'tips'->3->>'n')::int = (select n from tf_tips order by n offset 3 limit 1), 'tips day3 order';
  -- Бүгд нээгдсэний дараа: жагсаалт бүтэн, өнөөдрийнх эргэнэ. Туршилтын хос live биш зөвлөмжийг ч харна.
  update tf_couples set created_at = now() - make_interval(days => i + 2) where id = cid;
  r := tf_tips(json_build_object('token', ta));
  assert jsonb_array_length(r->'tips') = i, 'tips all count';
  assert (r->>'today')::int = (r->'tips'->2->>'n')::int, 'tips wrap today ' || (r->>'today');
  assert exists (select 1 from jsonb_array_elements(r->'tips') x where (x->>'n')::int = 9000), 'test tip';
  update tf_couples set created_at = now() where id = cid;

  -- ── «Хэн нь илүү?»: хоёулаа сонгосон бол л нээгдэнэ, тохирсон = өөр өөр тал ──
  -- Өмнө нь багцын мэдэгдэл явсан ч «Хэн нь илүү?»-гийн мэдэгдэл хаагдахгүй (2026-12-10 алдаа: цагт нэг гэсэн хязгаар бүх
  -- тоглоомд НЭГ байсан тул багцын дараах цагт «Хэн нь илүү?» тоглосныг хайрт нь огт мэддэггүй байв).
  perform tf_note(mb, 'Өмнөх багцын мэдэгдэл', 'play', 'pack:x');
  update tf_members set play_push_at = now() where id = ma;
  assert tf_who_answer(json_build_object('token', ta, 'n', 9000, 'pick', 2))->>'why' = 'bad', 'who bad pick';
  assert (tf_who_answer(json_build_object('token', ta, 'n', 9000, 'pick', 0))->>'ok')::boolean, 'who a';
  assert tf_who_answer(json_build_object('token', ta, 'n', 9000, 'pick', 1))->>'why' = 'done', 'who twice';
  r := tf_more(json_build_object('token', ta));
  assert not exists (select 1 from jsonb_array_elements(r->'who'->'res') x where (x->>'n')::int = 9000), 'who not open yet';
  r := tf_more(json_build_object('token', tb));
  assert (r->'who'->>'wait')::int >= 1 and (r->'who'->'next'->>'n')::int = 9000, 'partner answered first ' || (r->'who')::text;
  s := tf_state(json_build_object('token', tb));
  assert (s->'todo'->>'who')::int >= 1, 'todo who ' || left(s::text, 300);
  assert (tf_who_answer(json_build_object('token', tb, 'n', 9000, 'pick', 1))->>'ok')::boolean, 'who b';
  r := tf_more(json_build_object('token', ta));
  assert (r->'who'->>'agree')::int = 1 and (r->'who'->>'n')::int = 1, 'agree ' || (r->'who')::text;
  assert exists (select 1 from jsonb_array_elements(r->'who'->'res') x where (x->>'n')::int = 9000 and (x->>'mp')::int = 0 and (x->>'tp')::int = 1), 'res';
  assert exists (select 1 from tf_notes where member_id = mb and go = 'who'), 'who note after pack note';
  -- Нэг тоглоомд цагт нэг мэдэгдэл: А дахин тоглоход Б-д хоёр дахь мэдэгдэл очихгүй.
  select n into v_n from tf_who_q where live and n <> 9000 order by n limit 1;
  assert (tf_who_answer(json_build_object('token', ta, 'n', v_n, 'pick', 0))->>'ok')::boolean, 'who a second';
  assert (select count(*) from tf_notes where member_id = mb and go = 'who') = 1, 'who note once per hour';

  -- ── 7 хоногийн даалгавар: долоо хоногт нэг, хоёулаа хийвэл биелнэ, нэг удаа солино ──
  r := tf_more(json_build_object('token', ta));
  v_n := (r->'week'->'cur'->>'n')::int;
  assert v_n is not null, 'week assigned ' || (r->'week')::text;
  assert ((tf_more(json_build_object('token', tb)))->'week'->'cur'->>'n')::int = v_n, 'same challenge for both';
  assert tf_week_set(json_build_object('token', ta, 'n', v_n + 1, 'act', 'done'))->>'why' = 'stale', 'stale n';
  assert (r->'week'->>'swap')::boolean, 'can swap';
  assert (tf_week_set(json_build_object('token', ta, 'n', v_n, 'act', 'swap'))->>'ok')::boolean, 'swap';
  r := tf_more(json_build_object('token', ta));
  v_n2 := (r->'week'->'cur'->>'n')::int;
  assert v_n2 is not null and v_n2 <> v_n and not (r->'week'->>'swap')::boolean, 'swapped once ' || (r->'week')::text;
  assert tf_week_set(json_build_object('token', ta, 'n', v_n2, 'act', 'swap'))->>'why' = 'swap', 'second swap denied';
  assert (tf_week_set(json_build_object('token', ta, 'n', v_n2, 'act', 'done'))->>'ok')::boolean, 'done a';
  assert (tf_week_set(json_build_object('token', ta, 'n', v_n2, 'act', 'done'))->>'ok')::boolean, 'done a twice ok';
  assert (select count(*) from tf_notes where member_id = mb and go = 'week') = 1, 'week note once';
  r := tf_more(json_build_object('token', tb));
  assert (r->'week'->'cur'->>'them')::boolean and not (r->'week'->'cur'->>'me')::boolean, 'partner sees done';
  assert (tf_week_set(json_build_object('token', tb, 'n', v_n2, 'act', 'done'))->>'ok')::boolean, 'done b';
  r := tf_more(json_build_object('token', ta));
  assert (r->'week'->>'both')::int = 1, 'both done';
  assert (tf_week_set(json_build_object('token', ta, 'n', v_n2, 'act', 'undo'))->>'ok')::boolean, 'undo';
  assert ((tf_more(json_build_object('token', ta)))->'week'->>'both')::int = 0, 'undo counts';

  -- ── Хувийн зураг ──
  assert tf_avatar_put(json_build_object('token', ta, 'img', 'data:image/png;base64,AAAA'))->>'why' = 'bad', 'png denied';
  assert tf_avatar_put(json_build_object('token', ta, 'img', 'data:image/jpeg;base64,' || repeat('A', 15000)))->>'why' = 'bad', 'too big';
  assert tf_avatar_put(json_build_object('token', ta, 'img', 'data:image/jpeg;base64,AA"><script>'))->>'why' = 'bad', 'junk';
  r := tf_avatar_put(json_build_object('token', ta, 'img', img));
  assert (r->>'ok')::boolean and (r->>'v')::int >= 1, 'avatar put';
  s := tf_state(json_build_object('token', tb));
  assert (s->'av'->>'them')::int = (r->>'v')::int and (s->'av'->>'me')::int = 0, 'state av ' || (s->'av')::text;
  assert tf_avatar_get(json_build_object('token', tb, 'who', 'them'))->>'img' = img, 'partner gets avatar';
  assert tf_avatar_get(json_build_object('token', ta, 'who', 'me'))->>'img' = img, 'me gets avatar';
  assert tf_avatar_get(json_build_object('token', tc, 'who', 'them'))->>'img' is null, 'stranger none';
  assert (tf_avatar_put(json_build_object('token', ta, 'img', ''))->>'v')::int = 0, 'avatar delete';
  assert ((tf_state(json_build_object('token', tb)))->'av'->>'them')::int = 0, 'deleted av';
  perform tf_avatar_put(json_build_object('token', ta, 'img', img));
  -- Шинэ хос эхлүүлэхэд зураг дагана
  perform tf_end(json_build_object('token', tb));
  r := tf_restart(json_build_object('token', ta));
  assert (r->>'ok')::boolean, 'restart ' || r::text;
  assert tf_avatar_get(json_build_object('token', ta, 'who', 'me'))->>'img' = img, 'avatar moved';

  -- ── Бүртгэл устгахад шинэ хүснэгтээс ч устна ──
  assert (tf_delete_account(json_build_object('token', tb))->>'ok')::boolean, 'delete b';
  assert not exists (select 1 from tf_who_a where member_id = mb) and not exists (select 1 from tf_week_done where member_id = mb), 'b rows gone';
  assert (tf_delete_account(json_build_object('token', ta))->>'ok')::boolean, 'delete a';
  assert not exists (select 1 from tf_week where couple_id = cid) and not exists (select 1 from tf_who_a where couple_id = cid), 'couple rows gone';
  perform tf_delete_account(json_build_object('token', tc));
  raise notice 'PLAY2 TESTS PASSED';

  -- ── Хоёуланд нь ИЖИЛ асуулт (2026-12-25): хязгаар хосоор, хоцорсон хүн гүйцэж хариулна ──
  a := tf_create('{"name":"Ижил","test":true}'); ta := a->>'token';
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Ижил2')); tb := b->>'token';
  ma := tf_auth(ta); mb := tf_auth(tb);
  -- 1 дэх өдөр зөвхөн А тоглоно.
  for i in 1..10 loop
    perform tf_who_answer(json_build_object('token', ta, 'n', tf_more(json_build_object('token', ta))->'who'->'next'->'n', 'pick', 0));
  end loop;
  r := tf_more(json_build_object('token', ta))->'who';
  assert (r->>'left')::int = 0 and (r->>'day')::int = 10 and (r->>'mine')::int = 10, 'same: a day1 ' || r::text;
  assert tf_who_answer(json_build_object('token', ta, 'n', r->'next'->'n', 'pick', 0))->>'why' = 'day', 'same: cap';
  update tf_who_a set created_at = created_at - interval '1 day' where member_id = ma;
  -- 2 дахь өдөр А дараагийн 10-ыг, Б өчигдрийнхийг НӨХӨӨД өнөөдрийнхийг хариулна: хоёулаа ижил 20 асуулт.
  for i in 1..10 loop
    perform tf_who_answer(json_build_object('token', ta, 'n', tf_more(json_build_object('token', ta))->'who'->'next'->'n', 'pick', 0));
  end loop;
  r := tf_more(json_build_object('token', tb))->'who';
  assert (r->>'left')::int = 20 and (r->>'day')::int = 20, 'same: b catches up ' || r::text;
  for i in 1..20 loop
    assert (tf_who_answer(json_build_object('token', tb, 'n', tf_more(json_build_object('token', tb))->'who'->'next'->'n', 'pick', 1))->>'ok')::boolean, 'same: b ' || i;
  end loop;
  r := tf_more(json_build_object('token', tb))->'who';
  assert (r->>'left')::int = 0 and (r->>'n')::int = 20 and (r->>'agree')::int = 20 and (r->>'wait')::int = 0, 'same: b done ' || r::text;
  assert tf_who_answer(json_build_object('token', tb, 'n', r->'next'->'n', 'pick', 0))->>'why' = 'day', 'same: b cannot run ahead';
  assert not exists ((select n from tf_who_a where member_id = ma except select n from tf_who_a where member_id = mb)
    union all (select n from tf_who_a where member_id = mb except select n from tf_who_a where member_id = ma)), 'same: sets differ';
  -- Зэрэг тоглоход ч хос өдөрт 5 шинэ асуулт («Хэр сайн мэдэх вэ?»).
  for i in 1..3 loop
    perform tf_quiz_answer(json_build_object('token', ta, 'n', tf_more(json_build_object('token', ta))->'quiz'->'next'->'n', 'self', 0, 'guess', 0));
  end loop;
  for i in 1..5 loop
    assert (tf_quiz_answer(json_build_object('token', tb, 'n', tf_more(json_build_object('token', tb))->'quiz'->'next'->'n', 'self', 0, 'guess', 0))->>'ok')::boolean, 'same: quiz b ' || i;
  end loop;
  r := tf_more(json_build_object('token', ta))->'quiz';
  assert (r->>'left')::int = 2 and (r->>'wait')::int = 2 and (r->>'day')::int = 5, 'same: quiz a rest ' || r::text;
  assert (tf_more(json_build_object('token', tb))->'quiz'->>'left')::int = 0, 'same: quiz b cap';
end $$;

-- ── anon хил: шинэ хүснэгтэд шууд хандахгүй, туслах функц хаалттай ──
set role anon;
do $$ begin
  perform tf_who_answer('{"token":"x"}'); perform tf_week_set('{"token":"x"}'); perform tf_tips('{"token":"x"}');
  perform tf_avatar_put('{"token":"x"}'); perform tf_avatar_get('{"token":"x"}');
  begin perform 1 from tf_who_a limit 1; raise exception 'anon who_a'; exception when insufficient_privilege then null; end;
  begin perform 1 from tf_week_ch limit 1; raise exception 'anon week_ch'; exception when insufficient_privilege then null; end;
  begin perform tf_week_pick(1); raise exception 'anon week_pick'; exception when insufficient_privilege then null; end;
  raise notice 'PLAY2 ANON BOUNDARY OK';
end $$;
reset role;
