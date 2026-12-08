-- ═════════════════════════════════════════════════════════════════════════
-- TWOFESS: ХОС ХОЁР НЭГ АСУУЛТАД НУУЦААР ХАРИУЛНА, ХОЁУЛАА ХАРИУЛСНЫ ДАРАА НЭЭГДЭНЭ (2026-12-07)
--
-- Урсгал: нэг нь нэрээ бичээд хос үүсгэнэ (урилгын код авна) → нөгөө нь урилгын холбоосоор нэгдэнэ.
-- Өдөр бүр нэг асуулт (Улаанбаатарын цагаар). Хоёулаа хариулсны дараа л бие биеийнхээ хариултыг харна.
-- Дараагийн асуулт хоёулаа хариулсны ДАРААГИЙН өдөр нээгдэнэ (тэр өдөр хариултаа харна; өдөр алгасвал асуулт хүлээж байна).
--
-- ХИЛ: ⛔ хүснэгт anon-д ХААЛТТАЙ, зөвхөн 6 функц нээлттэй (security definer): tf_create, tf_join, tf_state, tf_answer,
--      tf_push_save, tf_push_off.
--      Хүн бүр өөрийн нууц токентой (утсанд хадгална), DB-д токены sha256 л хадгалагдана.
--      Хосын хариултыг ЗӨВХӨН өөрөө хариулсан хүнд өгнө (сервер шийднэ, апп биш).
--      Хязгаар: нэг IP-ээс цагт 20 хос үүсгэх, 60 нэгдэх оролдлого.
-- ГАРААР ажиллуулна. Идемпотент. Kittera-гийн сервер:
--   ssh -i ~/.ssh/kittera root@api.kittera.com 'cd /opt/games && docker compose exec -T db psql -U games -d games -v ON_ERROR_STOP=1' < db/twofess.sql
-- Асуултууд: db/twofess_questions.sql (дараалал = pos).
-- Мэдэгдэл (2026-12-08): утасны push. Илгээгч = серверийн `push` үйлчилгээ (/opt/games/push/push.py), энэ файл зөвхөн
--   бүртгэл (tf_push), «хайрт чинь хариуллаа» дараалал (tf_push_queue), өдөр бүрийн асуулт (tf_push_daily) өгнө.
-- ═════════════════════════════════════════════════════════════════════════

begin;

create table if not exists tf_couples (
  id          bigserial primary key,
  invite      text not null unique,
  created_at  timestamptz not null default now(),
  cur         integer not null default 0,          -- одоогийн асуултын pos
  cur_day     date not null,                        -- одоогийн асуулт нээгдсэн өдөр (УБ)
  ip_hash     text not null default ''
);
-- Хоёулаа одоогийн асуултад хариулсан өдөр. Дараагийн асуулт ҮҮНЭЭС ХОЙШ өдөр нээгдэнэ (хариултаа харах өдөр үлдэнэ).
alter table tf_couples add column if not exists done_day date;

create table if not exists tf_members (
  id          bigserial primary key,
  couple_id   bigint not null references tf_couples(id),
  name        text not null,
  token_hash  text not null unique,
  created_at  timestamptz not null default now(),
  last_seen   timestamptz not null default now(),
  constraint tf_members_name_chk check (char_length(name) between 1 and 24)
);
create index if not exists tf_members_couple_idx on tf_members (couple_id);

-- Хэмжүүр (2026-12-08): Meowfess-тэй ИЖИЛ 5 хэмжүүр удирдлагад гарна (kittera-site db/games_admin.sql).
-- device = утасны санамсаргүй дугаар (localStorage tf_dev), src = хаанаас ирсэн ангилал. Нэр, утас, IP хадгалахгүй.
alter table tf_members add column if not exists device text not null default '';
alter table tf_members add column if not exists src text not null default '';
alter table tf_couples add column if not exists is_test boolean not null default false;

create table if not exists tf_questions (
  pos  integer primary key,
  q    text not null,
  constraint tf_q_len_chk check (char_length(q) between 8 and 200)
);

create table if not exists tf_answers (
  member_id   bigint not null references tf_members(id),
  couple_id   bigint not null references tf_couples(id),
  pos         integer not null,
  a           text not null,
  created_at  timestamptz not null default now(),
  primary key (member_id, pos),
  constraint tf_a_len_chk check (char_length(a) between 1 and 500)
);
create index if not exists tf_answers_couple_idx on tf_answers (couple_id, pos);

create table if not exists tf_hits (
  id       bigserial primary key,
  ip_hash  text not null,
  kind     text not null,     -- create | join
  at       timestamptz not null default now()
);
create index if not exists tf_hits_idx on tf_hits (ip_hash, kind, at desc);

-- ── Мэдэгдэл (2026-12-08) ──────────────────────────────────────────────────
-- notify_hour = өдөр бүрийн асуулт ирэх цаг (УБ), daily_sent = тэр өдрийн мэдэгдэл явсан (давтахгүй).
alter table tf_members add column if not exists notify_hour smallint not null default 19;
alter table tf_members add column if not exists daily_sent date;
-- Утас бүрийн push бүртгэл. endpoint = push үйлчилгээний хаяг (зөвхөн Google, Apple, Mozilla, Microsoft).
create table if not exists tf_push (
  id          bigserial primary key,
  member_id   bigint not null references tf_members(id),
  endpoint    text not null unique,
  p256dh      text not null,
  auth        text not null,
  created_at  timestamptz not null default now(),
  last_ok     timestamptz,
  fails       integer not null default 0
);
create index if not exists tf_push_member_idx on tf_push (member_id);
-- «Хайрт чинь хариуллаа / нэгдлээ» гэх мэт нэг удаагийн мэдэгдэл. Илгээгч явуулаад sent_at тавина.
create table if not exists tf_push_queue (
  id          bigserial primary key,
  member_id   bigint not null references tf_members(id),
  body        text not null,
  created_at  timestamptz not null default now(),
  sent_at     timestamptz
);
create index if not exists tf_push_queue_open_idx on tf_push_queue (id) where sent_at is null;

-- ── туслах ────────────────────────────────────────────────────────────────
create or replace function public.tf_today()
returns date language sql stable as $$ select (now() at time zone 'Asia/Ulaanbaatar')::date $$;

create or replace function public.tf_ip_hash()
returns text language plpgsql stable set search_path = public, pg_temp as $$
declare v_hdr jsonb; v_ip text;
begin
  begin v_hdr := coalesce(nullif(current_setting('request.headers', true), '')::jsonb, '{}'::jsonb);
  exception when others then v_hdr := '{}'::jsonb; end;
  v_ip := btrim(split_part(coalesce(v_hdr->>'x-forwarded-for', v_hdr->>'x-real-ip', ''), ',', 1));
  return case when v_ip = '' then '' else left(md5('twofess:' || v_ip), 12) end;
end $$;

create or replace function public.tf_hash(t text)
returns text language sql immutable as $$ select encode(sha256(convert_to(t, 'UTF8')), 'hex') $$;

create or replace function public.tf_new_token()
returns text language sql volatile as $$ select replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '') $$;

create or replace function public.tf_clean_name(n text)
returns text language sql immutable as $$ select left(btrim(regexp_replace(coalesce(n, ''), '\s+', ' ', 'g')), 24) $$;

-- Хоёулаа хариулсан өдрөөс (done_day) хойш шинэ өдөр болсон бол дараагийн асуулт руу нэг алхам.
-- tf_advance_on = өдрийг өгч болдог хувилбар (өдөр бүрийн мэдэгдэл, тест), tf_advance = өнөөдрөөр.
create or replace function public.tf_advance_on(cid bigint, v_day date)
returns void language plpgsql set search_path = public, pg_temp as $$
declare c record; n_q int;
begin
  select * into c from tf_couples where id = cid for update;
  if not found or c.done_day is null or c.done_day >= v_day then return; end if;
  select count(*) into n_q from tf_questions;
  if c.cur + 1 < n_q then
    update tf_couples set cur = c.cur + 1, cur_day = v_day, done_day = null where id = cid;
  end if;
end $$;

create or replace function public.tf_advance(cid bigint)
returns void language sql set search_path = public, pg_temp as $$ select tf_advance_on(cid, tf_today()) $$;

-- Хайртад нь мэдэгдэл дараалуулна (утсандаа мэдэгдэл асаасан бол л). Алдаа гарсан ч хариулт, нэгдэлт УНАХГҮЙ.
create or replace function public.tf_push_enqueue(v_member bigint, v_body text)
returns void language plpgsql set search_path = public, pg_temp as $$
begin
  if v_member is null or not exists (select 1 from tf_push where member_id = v_member) then return; end if;
  insert into tf_push_queue (member_id, body) values (v_member, left(v_body, 200));
exception when others then
  return;
end $$;

create or replace function public.tf_dev(x text) returns text language sql immutable as $$
  select case when coalesce(x,'') ~ '^[a-z0-9]{6,24}$' then x else '' end $$;
create or replace function public.tf_src(x text) returns text language sql immutable as $$
  select case when coalesce(x,'') in ('direct','facebook','messenger','instagram','tiktok','google','kittera','other') then x else '' end $$;

-- ── PostgREST: POST /rpc/tf_create  {name}  →  {ok, token, invite} ──────────
create or replace function public.tf_create(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_name text; v_hash text; v_inv text; v_tok text; v_cid bigint; i int;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  if p is null or jsonb_typeof(p) <> 'object' then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  v_name := tf_clean_name(p->>'name');
  if v_name = '' then return jsonb_build_object('ok', false, 'why', 'name'); end if;
  v_hash := tf_ip_hash();
  if v_hash <> '' and (select count(*) from tf_hits where ip_hash = v_hash and kind = 'create' and at > now() - interval '1 hour') >= 20 then
    return jsonb_build_object('ok', false, 'why', 'limit');
  end if;
  insert into tf_hits (ip_hash, kind) values (v_hash, 'create');
  for i in 1..10 loop
    v_inv := translate(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8), '01', 'xy');
    exit when not exists (select 1 from tf_couples where invite = v_inv);
  end loop;
  insert into tf_couples (invite, cur_day, ip_hash, is_test) values (v_inv, tf_today(), v_hash, coalesce((p->>'test')::boolean, false)) returning id into v_cid;
  v_tok := tf_new_token();
  insert into tf_members (couple_id, name, token_hash, device, src) values (v_cid, v_name, tf_hash(v_tok), tf_dev(p->>'device'), tf_src(p->>'src'));
  return jsonb_build_object('ok', true, 'token', v_tok, 'invite', v_inv);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_join  {invite, name}  →  {ok, token} | why: gone · full · limit ──
create or replace function public.tf_join(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_name text; v_hash text; v_inv text; v_tok text; c record; n int;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  if p is null or jsonb_typeof(p) <> 'object' then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  v_inv := lower(btrim(coalesce(p->>'invite', '')));
  v_name := tf_clean_name(p->>'name');
  if v_inv !~ '^[a-z0-9]{8}$' then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
  v_hash := tf_ip_hash();
  if v_hash <> '' and (select count(*) from tf_hits where ip_hash = v_hash and kind = 'join' and at > now() - interval '1 hour') >= 60 then
    return jsonb_build_object('ok', false, 'why', 'limit');
  end if;
  insert into tf_hits (ip_hash, kind) values (v_hash, 'join');
  select * into c from tf_couples where invite = v_inv for update;
  if not found then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
  select count(*) into n from tf_members where couple_id = c.id;
  if n >= 2 then return jsonb_build_object('ok', false, 'why', 'full'); end if;
  if v_name = '' then
    -- Нэр бичихээс өмнө урилга хүчинтэй эсэхийг шалгаж, урьсан хүний нэрийг буцаана.
    return jsonb_build_object('ok', true, 'check', true,
      'from', (select name from tf_members where couple_id = c.id order by id limit 1));
  end if;
  v_tok := tf_new_token();
  insert into tf_members (couple_id, name, token_hash, device, src) values (c.id, v_name, tf_hash(v_tok), tf_dev(p->>'device'), tf_src(p->>'src'));
  perform tf_push_enqueue((select id from tf_members where couple_id = c.id order by id limit 1),
                          v_name || ' чамтай нэгдлээ. Өнөөдрийн асуулт хүлээж байна.');
  return jsonb_build_object('ok', true, 'token', v_tok);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_state  {token}  →  хос, өнөөдрийн асуулт, түүх ───────────────
create or replace function public.tf_state(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; partner record; v_q text; mine text; theirs text; v_hist jsonb; n_q int;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where token_hash = tf_hash(coalesce(p->>'token', ''));
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  update tf_members set last_seen = now() where id = m.id;
  perform tf_advance(m.couple_id);
  select * into c from tf_couples where id = m.couple_id;
  select * into partner from tf_members where couple_id = c.id and id <> m.id order by id limit 1;
  select q into v_q from tf_questions where pos = c.cur;
  select count(*) into n_q from tf_questions;
  select a into mine from tf_answers where member_id = m.id and pos = c.cur;
  if partner.id is not null then
    select a into theirs from tf_answers where member_id = partner.id and pos = c.cur;
  end if;
  -- Өмнөх асуултууд: зөвхөн хоёулаа хариулсан нь.
  select coalesce(jsonb_agg(jsonb_build_object('pos', x.pos, 'q', q.q, 'mine', x.mine, 'theirs', x.theirs, 'at', x.at) order by x.pos desc), '[]'::jsonb)
    into v_hist
    from (
      select a1.pos, a1.a as mine, a2.a as theirs, greatest(a1.created_at, a2.created_at) as at
        from tf_answers a1
        join tf_answers a2 on a2.pos = a1.pos and a2.member_id = partner.id
       where a1.member_id = m.id and a1.pos < c.cur
    ) x join tf_questions q on q.pos = x.pos;
  return jsonb_build_object(
    'ok', true,
    'me', m.name,
    'partner', partner.name,
    'invite', case when partner.id is null then c.invite end,
    'day', c.cur + 1,
    'total', n_q,
    'q', v_q,
    'pos', c.cur,
    'mine', mine,
    'theirs_done', theirs is not null,
    'theirs', case when mine is not null then theirs end,
    'last', c.cur + 1 >= n_q,
    'history', v_hist,
    'hour', m.notify_hour,
    'push', exists (select 1 from tf_push where member_id = m.id)
  );
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_answer  {token, pos, a}  →  {ok} | why: auth · late · done · len ──
create or replace function public.tf_answer(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; v_a text; v_pos int; v_partner bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where token_hash = tf_hash(coalesce(p->>'token', ''));
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  -- Хосын мөрийг түгжинэ: хоёулаа зэрэг хариулсан ч done_day заавал тавигдана.
  select * into c from tf_couples where id = m.couple_id for update;
  v_pos := case when (p->>'pos') ~ '^[0-9]{1,5}$' then (p->>'pos')::int else -1 end;
  if v_pos <> c.cur then return jsonb_build_object('ok', false, 'why', 'late'); end if;
  v_a := btrim(coalesce(p->>'a', ''));
  if char_length(v_a) < 1 or char_length(v_a) > 500 then return jsonb_build_object('ok', false, 'why', 'len'); end if;
  if exists (select 1 from tf_answers where member_id = m.id and pos = v_pos) then
    return jsonb_build_object('ok', false, 'why', 'done');
  end if;
  insert into tf_answers (member_id, couple_id, pos, a) values (m.id, c.id, v_pos, v_a);
  if (select count(*) from tf_answers where couple_id = c.id and pos = v_pos) = 2 then
    update tf_couples set done_day = tf_today() where id = c.id and done_day is null;
  end if;
  -- Хайртад: тэр аль хэдийн хариулсан бол хариултууд нээгдлээ, эс бөгөөс түүний ээлж. Хариултын бичвэр мэдэгдэлд ОРОХГҮЙ.
  select id into v_partner from tf_members where couple_id = c.id and id <> m.id order by id limit 1;
  if v_partner is not null then
    perform tf_push_enqueue(v_partner, m.name || case
      when exists (select 1 from tf_answers where member_id = v_partner and pos = v_pos)
      then ' хариуллаа. Хоёулангийн хариулт нээгдлээ.' else ' хариуллаа. Одоо чиний ээлж.' end);
  end if;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_push_save  {token, endpoint?, p256dh?, auth?, hour?}  →  {ok, hour} ──────────────
-- Утсаа мэдэгдэлд бүртгэнэ эсвэл зөвхөн цагаа солино (endpoint-гүй). Нэг хүнд хамгийн сүүлийн 5 утас.
create or replace function public.tf_push_save(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v_ep text; v_k text; v_a text; v_h int;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  if p is null or jsonb_typeof(p) <> 'object' then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  select * into m from tf_members where token_hash = tf_hash(coalesce(p->>'token', ''));
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  v_h := case when coalesce(p->>'hour', '') ~ '^[0-9]{1,2}$' then (p->>'hour')::int end;
  if v_h between 6 and 23 then update tf_members set notify_hour = v_h where id = m.id; end if;
  v_ep := coalesce(p->>'endpoint', '');
  if v_ep <> '' then
    v_k := coalesce(p->>'p256dh', ''); v_a := coalesce(p->>'auth', '');
    -- Зөвхөн мэдэгдлийн том үйлчилгээ: сервер дурын хаяг руу хүсэлт илгээх ёсгүй.
    if char_length(v_ep) > 800
       or v_ep !~ '^https://(fcm\.googleapis\.com|web\.push\.apple\.com|updates\.push\.services\.mozilla\.com|[a-z0-9-]+\.notify\.windows\.com)/'
       or v_k !~ '^[A-Za-z0-9_=-]{40,200}$' or v_a !~ '^[A-Za-z0-9_=-]{10,100}$' then
      return jsonb_build_object('ok', false, 'why', 'bad');
    end if;
    insert into tf_push (member_id, endpoint, p256dh, auth) values (m.id, v_ep, v_k, v_a)
      on conflict (endpoint) do update set member_id = excluded.member_id, p256dh = excluded.p256dh,
        auth = excluded.auth, created_at = now(), fails = 0;
    delete from tf_push where member_id = m.id
       and id not in (select id from tf_push where member_id = m.id order by created_at desc, id desc limit 5);
    -- Цаг нь өнгөрсөн бол өнөөдрийн мэдэгдлийг явуулахгүй: хүн яг одоо апп дотор байна.
    if extract(hour from now() at time zone 'Asia/Ulaanbaatar') >= (select notify_hour from tf_members where id = m.id) then
      update tf_members set daily_sent = tf_today() where id = m.id;
    end if;
  end if;
  return jsonb_build_object('ok', true, 'hour', (select notify_hour from tf_members where id = m.id));
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_push_off  {token, endpoint}  →  {ok} ──────────────────────
create or replace function public.tf_push_off(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where token_hash = tf_hash(coalesce(p->>'token', ''));
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  delete from tf_push where member_id = m.id and endpoint = coalesce(p->>'endpoint', '');
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── Илгээгч л дууддаг (anon-д ХААЛТТАЙ): цаг нь болсон хүмүүсийн өдрийн асуулт ──────────────
-- Хоёулаа хосонд байгаа, мэдэгдэл асаасан, өнөөдөр хараахан аваагүй, цаг нь болсон хүн. Асуулт шинэ өдөр бол эхлээд
-- урагшлуулна. Өөрөө хариулчихсан, эсвэл хоёулаа өнөөдөр хариулсан бол юу ч явуулахгүй (зөвхөн тэмдэглэнэ).
create or replace function public.tf_push_daily(v_at timestamptz default now())
returns table(member_id bigint, body text) language plpgsql set search_path = public, pg_temp as $$
declare r record; c record; v_q text;
  v_day date := (v_at at time zone 'Asia/Ulaanbaatar')::date;
  v_hour int := extract(hour from v_at at time zone 'Asia/Ulaanbaatar')::int;
begin
  for r in
    select m.id, m.couple_id from tf_members m
     where m.notify_hour <= v_hour
       and m.daily_sent is distinct from v_day
       and exists (select 1 from tf_push x where x.member_id = m.id)
       and (select count(*) from tf_members y where y.couple_id = m.couple_id) = 2
     order by m.id
  loop
    perform tf_advance_on(r.couple_id, v_day);
    update tf_members set daily_sent = v_day where id = r.id;
    select * into c from tf_couples where id = r.couple_id;
    continue when c.done_day is not null;
    continue when exists (select 1 from tf_answers a where a.member_id = r.id and a.pos = c.cur);
    select q into v_q from tf_questions where pos = c.cur;
    continue when v_q is null;
    member_id := r.id;
    body := 'Өнөөдрийн асуулт: ' || v_q;
    return next;
  end loop;
end $$;

revoke all on function public.tf_today(), public.tf_ip_hash(), public.tf_hash(text), public.tf_new_token(),
  public.tf_clean_name(text), public.tf_advance(bigint), public.tf_advance_on(bigint, date),
  public.tf_push_enqueue(bigint, text), public.tf_push_daily(timestamptz) from public, anon, authenticated;
revoke all on function public.tf_dev(text), public.tf_src(text) from public, anon, authenticated;
revoke all on function public.tf_create(json), public.tf_join(json), public.tf_state(json), public.tf_answer(json),
  public.tf_push_save(json), public.tf_push_off(json) from public;
grant execute on function public.tf_create(json), public.tf_join(json), public.tf_state(json), public.tf_answer(json),
  public.tf_push_save(json), public.tf_push_off(json) to anon;
revoke all on tf_couples, tf_members, tf_questions, tf_answers, tf_hits, tf_push, tf_push_queue from public, anon, authenticated;
revoke all on sequence tf_couples_id_seq, tf_members_id_seq, tf_hits_id_seq, tf_push_id_seq, tf_push_queue_id_seq
  from public, anon, authenticated;

commit;

notify pgrst, 'reload schema';
