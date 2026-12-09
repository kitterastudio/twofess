-- Хонхыг өмнөх үйлдлээр нөхөх (2026-12-09, CEO «хонхонд юу ч гарахгүй, ядаж сүүлд хийсэн үйлдлүүд байх ёстой»).
-- Хонх 12-09-нөөс бүртгэж эхэлсэн тул түүнээс өмнөх хайртын үйлдэл (нэгдсэн, хариулсан, сэтгэл хөдлөл, сэтгэгдэл, сэтгэл санаа,
-- дурсамж, багц, «Хэр сайн мэдэх вэ?», хайрын хэлний тест, болзооны санаа) сүүлийн 60 хоногоор мөр болно.
-- Уншсанд тооцно (тоо нэмэгдэхгүй), анх болсон цагаараа. Давтан ажиллуулахад давхардахгүй: ижил хүн, төрөл, цагтай мөр байвал алгасна
-- (tf_note нь үйлдэлтэй НЭГ гүйлгээнд бичигддэг тул цаг нь ижил). Зөвхөн дуусаагүй, туршилтын бус хос.
--   ssh … 'cd /opt/games && docker compose exec -T db psql -U games -d games -v ON_ERROR_STOP=1' < db/twofess_notes_backfill.sql
begin;
with pairs as (
  select m.id as mid, p.id as pid, p.name as pname, c.id as cid
    from tf_members m
    join tf_couples c on c.id = m.couple_id and c.ended_at is null and not c.is_test
    join tf_members p on p.couple_id = m.couple_id and p.id <> m.id
   where m.moved_to is null and p.moved_to is null
),
ev as (
  select x.mid, 'join' as kind, x.pname || ' чамтай нэгдлээ.' as body, 'today' as go, p.created_at as at
    from pairs x join tf_members p on p.id = x.pid
   where x.pid > x.mid
  union all
  select x.mid, 'answer', x.pname || ' хариуллаа.', 'k:d' || a.pos, a.created_at
    from pairs x join tf_answers a on a.member_id = x.pid and a.couple_id = x.cid
  union all
  -- Сэтгэл хөдлөл, сэтгэгдлийг өдөр ба багцаар нэгтгэнэ (нэг оройн 17 мөр биш, нэг мөр).
  select g.mid, 'social',
         g.pname || case when g.n = 1 then ' чиний хариултад ' || g.em || ' дарлаа.'
                         else ' чиний ' || g.n || ' хариултад ' || g.em || ' дарлаа.' end,
         case when g.grp = 'd' then 'k:' || g.lastk else 'pack:' || g.grp end, g.at
    from (select x.mid, x.pname, case when r.k like 'p%' then split_part(substr(r.k, 2), '.', 1) else 'd' end as grp,
                 count(*) as n, string_agg(distinct r.emoji, '') as em, max(r.created_at) as at,
                 (array_agg(r.k order by r.created_at desc))[1] as lastk
            from pairs x join tf_reacts r on r.member_id = x.pid and r.couple_id = x.cid
           group by x.mid, x.pname, 3, (r.created_at at time zone 'Asia/Ulaanbaatar')::date) g
  union all
  select g.mid, 'social',
         g.pname || case when g.n = 1 then ' хариултын доор сэтгэгдэл бичлээ.'
                         else ' ' || g.n || ' хариултын доор сэтгэгдэл бичлээ.' end,
         case when g.grp = 'd' then 'k:' || g.lastk else 'pack:' || g.grp end, g.at
    from (select x.mid, x.pname, case when k.k like 'p%' then split_part(substr(k.k, 2), '.', 1) else 'd' end as grp,
                 count(*) as n, max(k.created_at) as at, (array_agg(k.k order by k.created_at desc))[1] as lastk
            from pairs x join tf_comments k on k.member_id = x.pid and k.couple_id = x.cid
           group by x.mid, x.pname, 3, (k.created_at at time zone 'Asia/Ulaanbaatar')::date) g
  union all
  select x.mid, 'social', x.pname || ' сэтгэл санаагаа хуваалцлаа: ' || case d.mood
      when 'happy' then '😊 Сайхан' when 'love' then '🥰 Хайртай' when 'calm' then '😌 Тайван' when 'tired' then '😴 Ядарсан'
      when 'sad' then '😔 Гунигтай' when 'worried' then '😟 Санаа зовсон' when 'angry' then '😤 Бухимдсан' else '🤒 Өвчтэй' end,
    'today', d.created_at
    from pairs x join tf_moods d on d.member_id = x.pid and d.couple_id = x.cid
  union all
  select x.mid, 'social', x.pname || ' шинэ дурсамж нэмлээ: ' || left(e.title, 60), 'mem', e.created_at
    from pairs x join tf_memories e on e.member_id = x.pid and e.couple_id = x.cid
  union all
  select x.mid, 'play', x.pname || ' «' || k.title || '» багцын нэг асуултад хариуллаа.', 'pack:' || k.id, max(a.created_at)
    from pairs x join tf_pack_a a on a.member_id = x.pid and a.couple_id = x.cid join tf_packs k on k.id = a.pack
   group by x.mid, x.pname, k.id, k.title, (a.created_at at time zone 'Asia/Ulaanbaatar')::date
  union all
  select x.mid, 'play', x.pname || ' «Хэр сайн мэдэх вэ?» тоглолоо.', 'quiz', max(q.created_at)
    from pairs x join tf_quiz_a q on q.member_id = x.pid and q.couple_id = x.cid
   group by x.mid, x.pname, (q.created_at at time zone 'Asia/Ulaanbaatar')::date
  union all
  select x.mid, 'play', x.pname || ' хайрын хэлний тест бөглөлөө.', 'test', t.created_at
    from pairs x join tf_test_a t on t.member_id = x.pid and t.couple_id = x.cid
  union all
  select x.mid, 'play', x.pname || ' болзооны санаа сонголоо.', 'dates', max(d.created_at)
    from pairs x join tf_dates d on d.member_id = x.pid and d.couple_id = x.cid
   group by x.mid, x.pname, (d.created_at at time zone 'Asia/Ulaanbaatar')::date
)
insert into tf_notes (member_id, kind, body, go, created_at, seen_at, read_at)
select ev.mid, ev.kind, left(ev.body, 200), ev.go, ev.at, now(), now()
  from ev
 where ev.at > now() - interval '60 days'
   and not exists (select 1 from tf_notes n where n.member_id = ev.mid and n.kind = ev.kind and n.created_at = ev.at);
commit;
