-- Twofess «Хэн нь илүү?»-гийн 560 асуултын тест (2026-12-25). Алдаа гарвал зогсоно, «WHO TESTS PASSED» гэж хэвлэнэ.
-- ⛔ Амьд DB дээр ЗӨВХӨН гүйлгээ дотор (тест хос үүсгэдэг; server_sync-ийн db-apply өөрөө ингэж ажиллуулна).
-- twofess_play2_content.sql, twofess_who_content.sql-ийн дараа ажиллуулна.
\set ON_ERROR_STOP 1
do $$
declare a jsonb; b jsonb; ta text; tb text; ma bigint; mb bigint; r jsonb; s jsonb; i int; v_n int; v_day int; h text;
begin
  assert (select count(*) from tf_who_q where n between 0 and 559 and live) = 560, 'count';
  assert (select count(distinct lower(q)) from tf_who_q where n between 0 and 559) = 560, 'distinct';

  -- Хуучин 60-ыг дуусгасан ЭНГИЙН (is_test биш) хос.
  a := tf_create('{"name":"Дуусгасан"}'); ta := a->>'token';
  b := tf_join(json_build_object('invite', a->>'invite', 'name', 'Хайрт нь')); tb := b->>'token';
  ma := tf_auth(ta); mb := tf_auth(tb);
  insert into tf_who_a (member_id, couple_id, n, pick, created_at)
    select m.id, m.couple_id, q.n, (q.n + (m.id = mb)::int) % 2, now() - interval '3 days'
      from tf_members m, tf_who_q q where m.id in (ma, mb) and q.n < 60;
  select md5(string_agg(member_id || ':' || n || ':' || pick || ':' || created_at, ',' order by member_id, n)) into h from tf_who_a where member_id in (ma, mb);

  -- Үргэлжлэл: хоёуланд нь 60-аас, ижил асуулт, ижил дараалал. Хоёр өдөр тоглуулна (Б хоёр дахь өдөр гүйцнэ).
  for v_day in 0..1 loop
    for i in 0..9 loop
      v_n := 60 + v_day * 10 + i;
      r := tf_more(json_build_object('token', ta))->'who';
      assert (r->'next'->>'n')::int = v_n and (r->>'total')::int >= 560 and (r->>'left')::int = 10 - i, 'a next ' || v_n || ' ' || (r - 'res')::text;
      assert (tf_who_answer(json_build_object('token', ta, 'n', v_n, 'pick', 0))->>'ok')::boolean, 'a answer ' || v_n;
    end loop;
    r := tf_more(json_build_object('token', ta))->'who';
    assert (r->>'left')::int = 0 and tf_who_answer(json_build_object('token', ta, 'n', v_n + 1, 'pick', 0))->>'why' = 'day', 'a day cap';
    if v_day = 0 then update tf_who_a set created_at = created_at - interval '1 day' where member_id = ma and n >= 60; end if;
  end loop;
  for i in 60..79 loop
    r := tf_more(json_build_object('token', tb))->'who';
    s := tf_more(json_build_object('token', ta))->'who';
    assert (r->'next'->>'n')::int = i and r->'next'->>'q' = (select q from tf_who_q where n = i), 'b next ' || i;
    assert (tf_who_answer(json_build_object('token', tb, 'n', i, 'pick', 1))->>'ok')::boolean, 'b answer ' || i;
  end loop;
  r := tf_more(json_build_object('token', tb))->'who';
  assert (r->>'n')::int = 80 and (r->>'agree')::int = 80 and (r->>'wait')::int = 0 and (r->>'left')::int = 0, 'b done ' || (r - 'res')::text;

  -- Хуучин 60 хариулт огт өөрчлөгдөөгүй.
  assert h = (select md5(string_agg(member_id || ':' || n || ':' || pick || ':' || created_at, ',' order by member_id, n)) from tf_who_a
               where member_id in (ma, mb) and n < 60), 'old answers changed';

  -- Сүүлчийн асуултыг хариулсны дараа «дууссан» болно (хоёулаа).
  insert into tf_who_a (member_id, couple_id, n, pick, created_at)
    select m.id, m.couple_id, q.n, 0, now() - interval '2 days' from tf_members m, tf_who_q q
     where m.id in (ma, mb) and q.live and q.n <> 559 on conflict do nothing;
  update tf_who_a set created_at = now() - interval '2 days' where member_id in (ma, mb);
  assert (tf_more(json_build_object('token', ta))->'who'->'next'->>'n')::int = 559, 'last';
  assert (tf_who_answer(json_build_object('token', ta, 'n', 559, 'pick', 0))->>'ok')::boolean, 'a last';
  assert (tf_who_answer(json_build_object('token', tb, 'n', 559, 'pick', 1))->>'ok')::boolean, 'b last';
  assert jsonb_typeof(tf_more(json_build_object('token', ta))->'who'->'next') = 'null', 'finished';

  perform tf_delete_account(json_build_object('token', tb));
  perform tf_delete_account(json_build_object('token', ta));
  assert not exists (select 1 from tf_who_a where member_id in (ma, mb)), 'cleaned';
  raise notice 'WHO TESTS PASSED';
end $$;
