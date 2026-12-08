-- ═════════════════════════════════════════════════════════════════════════
-- TWOFESS: ХОС ХОЁР НЭГ АСУУЛТАД НУУЦААР ХАРИУЛНА, ХОЁУЛАА ХАРИУЛСНЫ ДАРАА НЭЭГДЭНЭ (2026-12-07)
--
-- Урсгал: нэг нь нэрээ бичээд хос үүсгэнэ (урилгын код авна) → нөгөө нь урилгын холбоосоор нэгдэнэ.
-- Өдөр бүр нэг асуулт (Улаанбаатарын цагаар). Хоёулаа хариулсны дараа л бие биеийнхээ хариултыг харна.
-- Дараагийн асуулт хоёулаа хариулсны ДАРААГИЙН өдөр нээгдэнэ (тэр өдөр хариултаа харна; өдөр алгасвал асуулт хүлээж байна).
--
-- ХИЛ: ⛔ хүснэгт anon-д ХААЛТТАЙ, зөвхөн 17 функц нээлттэй (security definer): tf_create, tf_join, tf_state, tf_answer,
--      tf_push_save, tf_push_off, tf_info, tf_email_start, tf_email_verify, tf_email_login, tf_email_login_verify, tf_nudge,
--      tf_end, tf_restart, tf_rename, tf_logout, tf_delete_account.

--      Хүн бүр өөрийн нууц токентой (утсанд хадгална), DB-д токены sha256 л хадгалагдана.
--      Имэйлээр нэвтэрсэн утас бүр ӨӨРИЙН токентой (tf_tokens). Токеноос хүнийг ЗӨВХӨН tf_auth() олно.
--      Хосын хариултыг ЗӨВХӨН өөрөө хариулсан хүнд өгнө (сервер шийднэ, апп биш).
--      Хязгаар: нэг IP-ээс цагт 20 хос үүсгэх, 60 нэгдэх оролдлого.
-- ГАРААР ажиллуулна. Идемпотент. Kittera-гийн сервер:
--   ssh -i ~/.ssh/kittera root@api.kittera.com 'cd /opt/games && docker compose exec -T db psql -U games -d games -v ON_ERROR_STOP=1' < db/twofess.sql
-- Асуултууд: db/twofess_questions.sql (дараалал = pos).
-- Мэдэгдэл (2026-12-08): утасны push. Илгээгч = серверийн `push` үйлчилгээ (/opt/games/push/push.py), энэ файл зөвхөн
--   бүртгэл (tf_push), «хайрт чинь хариуллаа» дараалал (tf_push_queue), өдөр бүрийн асуулт (tf_push_daily) өгнө.
-- Имэйлээр нэвтрэх (2026-12-08): хүн имэйлээ кодоор холбоно → өөр утас, хөтөч, нүүр дэлгэцийн апп дээр имэйл + кодоор
--   нэвтэрнэ. Кодыг мөн `push` үйлчилгээ (Resend) илгээнэ. tf_config.mail = 'on' болтол имэйлийн функцууд 'off' буцаана.
-- Бүртгэлтэй эхэлнэ (2026-12-08, CEO «бүртгэл үүсгэж тоглодог байх ёстой»): шинэ хүн ч имэйл → код → нэр → хос үүсгэх/нэгдэх
--   (tf_email_login, tf_email_login_verify). Нэргүй хуучин зам (tf_create, tf_join) хуучин хуудсанд л үлдсэн.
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
-- Хайртаа сануулсан сүүлийн цаг (4 цагт нэг удаа).
alter table tf_members add column if not exists nudged_at timestamptz;
-- Хосоо дуусгах (2026-12-08, CEO «Paired шиг»): хос дууссан цаг, хэн дуусгасан. Хос дууссаны дараа хоёулаа бие биеийнхээ
-- хариултыг харахаа болино (юу ч устахгүй). Шинэ хос эхлэхэд хүн ШИНЭ мөр авна (хариулт (member_id, pos)-оор түлхүүрлэгдсэн),
-- хуучин мөр moved_to-оор шинэ мөр рүү заана: tf_auth хуучин токен бүрийг (утас, имэйлээр нэвтэрсэн утас) шинэ мөр рүү дагуулна.
alter table tf_couples add column if not exists ended_at timestamptz;
alter table tf_couples add column if not exists ended_by bigint;
alter table tf_members add column if not exists moved_to bigint references tf_members(id);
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

-- ── Имэйлээр нэвтрэх (2026-12-08) ─────────────────────────────────────────
-- Таних түлхүүр = tf_members.email_hash = sha256(pepper:имэйл), хэрэглэгчид email_hint (m***@gmail.com) харагдана.
-- Бүтэн хаяг tf_members.email (CEO 2026-12-08 «бүтнээр»): зөвхөн удирдлагад (kittera.com/admin), anon-д ХААЛТТАЙ.
--   Кодоор БАТАЛСНЫ дараа л бичигдэнэ: link = tf_email_codes.email_keep-ээс, login = хүний бичсэн хаягаас.
--   Өмнө холбосон хүний хаяг дараагийн удаа имэйлээр нэвтрэхэд нөхөгдөнө (өмнө нь хэш л хадгалдаг байсан).
-- tf_email_codes.email, code = ЗӨВХӨН илгээх хүртэл (илгээгч явуулаад NULL болгоно). Шалгалт code_hash-аар.
-- tf_config: pepper (нэг удаа үүснэ, СОЛИХГҮЙ: солибол холбосон бүх имэйл танигдахаа болино), mail (on | off),
--   mail_day (өдөрт илгээх дээд тоо, Resend-ийн үнэгүй хязгаар 100).
create table if not exists tf_config (key text primary key, value text not null);
insert into tf_config (key, value) values ('pepper', replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''))
  on conflict (key) do nothing;
insert into tf_config (key, value) values ('mail', 'off') on conflict (key) do nothing;
insert into tf_config (key, value) values ('mail_day', '90') on conflict (key) do nothing;

alter table tf_members add column if not exists email_hash text;
alter table tf_members add column if not exists email_hint text;
alter table tf_members add column if not exists email text;
create index if not exists tf_members_email_idx on tf_members (email_hash) where email_hash is not null;

-- Имэйлээр нэвтэрсэн утасны токен. Анхны утасны токен tf_members.token_hash-д хэвээр (хүчинтэй).
create table if not exists tf_tokens (
  id          bigserial primary key,
  member_id   bigint not null references tf_members(id),
  token_hash  text not null unique,
  created_at  timestamptz not null default now()
);
create index if not exists tf_tokens_member_idx on tf_tokens (member_id);

create table if not exists tf_email_codes (
  id          bigserial primary key,
  kind        text not null,                -- link (имэйлээ холбох) | login (имэйлээр нэвтрэх эсвэл бүртгүүлэх)
  member_id   bigint references tf_members(id),   -- login: бүртгэлгүй имэйлд null
  email_hash  text not null,
  email_hint  text not null,
  email       text,                          -- илгээх хүртэл л
  code        text,                          -- илгээх хүртэл л
  code_hash   text not null,
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null,
  attempts    integer not null default 0,
  used_at     timestamptz,
  sent_at     timestamptz,
  send_err    text,
  ip_hash     text not null default '',
  constraint tf_email_codes_kind_chk check (kind in ('link', 'login'))
);
alter table tf_email_codes alter column member_id drop not null;
alter table tf_email_codes add column if not exists email_keep text;  -- батлах хүртэл бүтэн хаяг (email-ийг илгээгч NULL болгодог)
create index if not exists tf_email_codes_hash_idx on tf_email_codes (email_hash, created_at desc);
create index if not exists tf_email_codes_member_idx on tf_email_codes (member_id, created_at desc);
create index if not exists tf_email_codes_open_idx on tf_email_codes (id) where sent_at is null;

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

-- Дараалсан өдөр (2026-12-08): хоёулаа хариулж дуусгасан өдрүүд (хоёр дахь хариултын УБ огноо). streak = өчигдөр эсвэл
-- өнөөдрөөр төгссөн дараалсан өдрийн тоо (өчигдөр хүртэл байвал өнөөдөр хараахан тасраагүй), best = хамгийн урт, today = өнөөдөр дууссан.
create or replace function public.tf_streak(cid bigint, out streak int, out best int, out today boolean)
language sql stable set search_path = public, pg_temp as $$
  with d as (
    select distinct (max(a.created_at) at time zone 'Asia/Ulaanbaatar')::date as day
      from tf_answers a where a.couple_id = cid
     group by a.pos having count(*) = 2
  ), g as (
    select day, day - (row_number() over (order by day))::int as grp from d
  ), runs as (
    select max(day) as e, count(*)::int as n from g group by grp
  )
  select coalesce((select n from runs where e >= tf_today() - 1 order by e desc limit 1), 0),
         coalesce((select max(n) from runs), 0),
         exists (select 1 from d where day = tf_today())
$$;

-- Хайртад нь мэдэгдэл дараалуулна (утсандаа мэдэгдэл асаасан бол л). Алдаа гарсан ч хариулт, нэгдэлт УНАХГҮЙ.
create or replace function public.tf_push_enqueue(v_member bigint, v_body text)
returns void language plpgsql set search_path = public, pg_temp as $$
begin
  if v_member is null or not exists (select 1 from tf_push where member_id = v_member) then return; end if;
  insert into tf_push_queue (member_id, body) values (v_member, left(v_body, 200));
  perform pg_notify('tf_wake', 'push');
exception when others then
  return;
end $$;

-- Токеноос хүн: анхны токен (tf_members) эсвэл имэйлээр нэвтэрсэн утасных (tf_tokens). Олдохгүй бол null.
-- Хүн шинэ хос эхлүүлсэн бол (moved_to) хамгийн сүүлийн мөр рүү дагуулна: нэг токен = нэг хүн, хос солигдсон ч.
create or replace function public.tf_auth(t text)
returns bigint language plpgsql stable set search_path = public, pg_temp as $$
declare v bigint; nxt bigint; i int := 0;
begin
  v := coalesce(
    (select id from tf_members where token_hash = tf_hash(coalesce(t, ''))),
    (select member_id from tf_tokens where token_hash = tf_hash(coalesce(t, ''))));
  while v is not null and i < 50 loop
    select moved_to into nxt from tf_members where id = v;
    exit when nxt is null;
    v := nxt; i := i + 1;
  end loop;
  return v;
end $$;

create or replace function public.tf_mail_on()
returns boolean language sql stable set search_path = public, pg_temp as $$
  select coalesce((select value = 'on' from tf_config where key = 'mail'), false) $$;

-- Имэйлийг жижиг үсэг болгож шалгана. Буруу бол ''.
create or replace function public.tf_email_norm(e text)
returns text language sql immutable as $$
  select case when char_length(x) <= 254 and x ~ '^[a-z0-9._%+-]+@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,24}$' then x else '' end
    from (select lower(btrim(coalesce(e, ''))) as x) s $$;

create or replace function public.tf_email_hash(e text)
returns text language sql stable set search_path = public, pg_temp as $$
  select tf_hash((select value from tf_config where key = 'pepper') || ':' || e) $$;

create or replace function public.tf_email_hint(e text)
returns text language sql immutable as $$
  select left(split_part(e, '@', 1), 1) || '***@' || split_part(e, '@', 2) $$;

-- 6 оронтой код (gen_random_uuid-ийн санамсаргүй 32 бит).
create or replace function public.tf_code_new()
returns text language sql volatile as $$
  select lpad(((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 8))::bit(32)::bigint) % 1000000)::text, 6, '0') $$;

create or replace function public.tf_code_hash(cid bigint, code text)
returns text language sql stable set search_path = public, pg_temp as $$
  select tf_hash((select value from tf_config where key = 'pepper') || ':code:' || cid || ':' || code) $$;

-- Өдрийн дээд тоонд хүрээгүй эсэх (бүх хүний нийт). Resend-ийн үнэгүй багц өдөрт 100.
create or replace function public.tf_mail_room()
returns boolean language sql stable set search_path = public, pg_temp as $$
  select (select count(*) from tf_email_codes where created_at > now() - interval '24 hours')
       < coalesce((select value::int from tf_config where key = 'mail_day'), 90) $$;

-- Код үүсгэж илгээгчийг сэрээнэ. Дуудагч хязгаарыг өмнө нь шалгасан байна.
create or replace function public.tf_code_issue(v_kind text, v_member bigint, v_email text, v_ip text)
returns void language plpgsql set search_path = public, pg_temp as $$
declare v_id bigint := nextval('tf_email_codes_id_seq'); v_code text := tf_code_new();
begin
  insert into tf_email_codes (id, kind, member_id, email_hash, email_hint, email, email_keep, code, code_hash, expires_at, ip_hash)
    values (v_id, v_kind, v_member, tf_email_hash(v_email), tf_email_hint(v_email), v_email, v_email, v_code,
            tf_code_hash(v_id, v_code), now() + interval '15 minutes', v_ip);
  perform pg_notify('tf_wake', 'mail');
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
  if not found or c.ended_at is not null then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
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
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  update tf_members set last_seen = now() where id = m.id;
  perform tf_advance(m.couple_id);
  select * into c from tf_couples where id = m.couple_id;
  select * into partner from tf_members where couple_id = c.id and id <> m.id order by id limit 1;
  -- Хос дууссан: асуулт, хариулт, түүх ӨГӨХГҮЙ (Paired шиг хуучин хамтрагчийн хариулт харагдахгүй). Шинэ хос = tf_restart.
  if c.ended_at is not null then
    return jsonb_build_object('ok', true, 'ended', true, 'ended_me', c.ended_by = m.id, 'me', m.name, 'partner', partner.name,
      'hour', m.notify_hour, 'push', exists (select 1 from tf_push where member_id = m.id),
      'mail', tf_mail_on(), 'email', m.email_hint);
  end if;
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
    'push', exists (select 1 from tf_push where member_id = m.id),
    'mail', tf_mail_on(),
    'email', m.email_hint,
    'since', to_char((c.created_at at time zone 'Asia/Ulaanbaatar')::date, 'YYYY-MM-DD'),
    'answered', (select count(*) from (select pos from tf_answers where couple_id = c.id group by pos having count(*) = 2) x),
    'streak', (select streak from tf_streak(c.id)),
    'best', (select best from tf_streak(c.id)),
    'streak_today', (select today from tf_streak(c.id)),
    'partner_push', partner.id is not null and exists (select 1 from tf_push where member_id = partner.id),
    'nudge_in', greatest(0, ceil(extract(epoch from (m.nudged_at + interval '4 hours' - now())) / 60))::int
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
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  -- Хосын мөрийг түгжинэ: хоёулаа зэрэг хариулсан ч done_day заавал тавигдана.
  select * into c from tf_couples where id = m.couple_id for update;
  if c.ended_at is not null then return jsonb_build_object('ok', false, 'why', 'ended'); end if;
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
  select * into m from tf_members where id = tf_auth(p->>'token');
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
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  delete from tf_push where member_id = m.id and endpoint = coalesce(p->>'endpoint', '');
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_nudge  {token}  →  {ok} | why: auth · alone · done · wait (minutes) · nopush ──────────
-- Хайртаа сануулах (2026-12-08): хайрт нь өнөөдрийн асуултад хариулаагүй бол түүний утсанд мэдэгдэл. 4 цагт нэг удаа.
-- Шөнө 23:00-08:00 бол илгээгч өглөө явуулна (дараалал). Хайрт нь мэдэгдэл асаагаагүй бол 'nopush' (апп мессежээр сануулахыг санал болгоно).
create or replace function public.tf_nudge(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; v_partner bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  select id into v_partner from tf_members where couple_id = m.couple_id and id <> m.id order by id limit 1;
  if v_partner is null then return jsonb_build_object('ok', false, 'why', 'alone'); end if;
  select * into c from tf_couples where id = m.couple_id;
  if c.ended_at is not null then return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  perform tf_advance(m.couple_id);
  select * into c from tf_couples where id = m.couple_id;
  if exists (select 1 from tf_answers where member_id = v_partner and pos = c.cur) then
    return jsonb_build_object('ok', false, 'why', 'done');
  end if;
  if m.nudged_at > now() - interval '4 hours' then
    return jsonb_build_object('ok', false, 'why', 'wait',
      'minutes', ceil(extract(epoch from (m.nudged_at + interval '4 hours' - now())) / 60)::int);
  end if;
  if not exists (select 1 from tf_push where member_id = v_partner) then
    return jsonb_build_object('ok', false, 'why', 'nopush');
  end if;
  update tf_members set nudged_at = now() where id = m.id;
  perform tf_push_enqueue(v_partner, m.name || ' чамайг хүлээж байна. Өнөөдрийн асуултад хариулаарай.');
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_end  {token}  →  {ok} | why: auth · alone ───────────────────────────────────────────
-- Хосоо дуусгах (2026-12-08): аль нэг нь дарна. Хоёулаа бие биеийнхээ хариултыг харахаа болино, асуулт, мэдэгдэл зогсоно.
-- Юу ч устахгүй (хариулт DB-д үлдэнэ, kittera.com/admin-д харагдана). Буцаах зам БАЙХГҮЙ: дахин хос болох бол шинээр урина.
-- Ганцаараа (хайрт нь нэгдээгүй) бол 'alone': дуусгах зүйл алга, шинэ урилгаар нэгдэхэд tf_restart өөрөө хаана.
create or replace function public.tf_end(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; v_partner bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  select * into c from tf_couples where id = m.couple_id for update;
  if c.ended_at is not null then return jsonb_build_object('ok', true); end if;
  select id into v_partner from tf_members where couple_id = c.id and id <> m.id order by id limit 1;
  if v_partner is null then return jsonb_build_object('ok', false, 'why', 'alone'); end if;
  update tf_couples set ended_at = now(), ended_by = m.id where id = c.id;
  perform tf_push_enqueue(v_partner, m.name || ' хосоо дуусгалаа. Хүсвэл шинэ хос эхлүүлж болно.');
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_restart  {token, invite?}  →  {ok, invite?} | why: auth · active · gone · full · own · limit ──
-- Шинэ хос: урилгагүй бол шинэ хос үүсгэнэ, урилгатай бол тэр хост нэгдэнэ. Зөвхөн хос нь дууссан, эсвэл ганцаараа (хайрт нь
-- нэгдээгүй) хүн: ганцаараа бол хуучин хүлээж буй урилга хаагдана. Хүн ШИНЭ мөр авна (нэр, утас, имэйл, мэдэгдэл шилжинэ),
-- хуучин мөр moved_to-оор шинэ мөр рүү заана. Токен солигдохгүй (tf_auth дагуулна).
create or replace function public.tf_restart(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; t record; n int; v_inv text; v_hash text; v_cid bigint; v_new bigint; i int;
  v_join boolean := false;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  if p is null or jsonb_typeof(p) <> 'object' then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  select * into c from tf_couples where id = m.couple_id for update;
  select count(*) into n from tf_members where couple_id = c.id;
  if c.ended_at is null and n >= 2 then return jsonb_build_object('ok', false, 'why', 'active'); end if;
  v_inv := lower(btrim(coalesce(p->>'invite', '')));
  v_hash := tf_ip_hash();
  if v_inv <> '' then
    if v_inv !~ '^[a-z0-9]{8}$' then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
    if v_hash <> '' and (select count(*) from tf_hits where ip_hash = v_hash and kind = 'join' and at > now() - interval '1 hour') >= 60 then
      return jsonb_build_object('ok', false, 'why', 'limit');
    end if;
    insert into tf_hits (ip_hash, kind) values (v_hash, 'join');
    select * into t from tf_couples where invite = v_inv for update;
    if not found or t.ended_at is not null then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
    if t.id = c.id then return jsonb_build_object('ok', false, 'why', 'own'); end if;
    if (select count(*) from tf_members where couple_id = t.id) >= 2 then return jsonb_build_object('ok', false, 'why', 'full'); end if;
    v_cid := t.id; v_join := true;
  else
    if v_hash <> '' and (select count(*) from tf_hits where ip_hash = v_hash and kind = 'create' and at > now() - interval '1 hour') >= 20 then
      return jsonb_build_object('ok', false, 'why', 'limit');
    end if;
    insert into tf_hits (ip_hash, kind) values (v_hash, 'create');
    for i in 1..10 loop
      v_inv := translate(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8), '01', 'xy');
      exit when not exists (select 1 from tf_couples where invite = v_inv);
    end loop;
    insert into tf_couples (invite, cur_day, ip_hash, is_test) values (v_inv, tf_today(), v_hash, c.is_test) returning id into v_cid;
  end if;
  -- Ганцаараа хүлээж байсан хос: урилгыг хаана (хэн ч нэгдэж чадахгүй болно).
  if c.ended_at is null then update tf_couples set ended_at = now(), ended_by = m.id where id = c.id; end if;
  insert into tf_members (couple_id, name, token_hash, device, src, notify_hour, email_hash, email_hint, email)
    values (v_cid, m.name, tf_hash(tf_new_token()), m.device, m.src, m.notify_hour, m.email_hash, m.email_hint, m.email)
    returning id into v_new;
  update tf_members set moved_to = v_new, email_hash = null, email_hint = null, email = null where id = m.id;
  update tf_push set member_id = v_new where member_id = m.id;
  if v_join then
    perform tf_push_enqueue((select id from tf_members where couple_id = v_cid and id <> v_new order by id limit 1),
                            m.name || ' чамтай нэгдлээ. Өнөөдрийн асуулт хүлээж байна.');
    return jsonb_build_object('ok', true, 'joined', true);
  end if;
  return jsonb_build_object('ok', true, 'invite', v_inv);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── «Миний бүртгэл» (2026-12-08, CEO «Тийм, хий») ─────────────────────────────────────────
-- POST /rpc/tf_rename  {token, name}  →  {ok, name} | why: auth · name
create or replace function public.tf_rename(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v_name text;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  v_name := tf_clean_name(p->>'name');
  if v_name = '' then return jsonb_build_object('ok', false, 'why', 'name'); end if;
  update tf_members set name = v_name where id = m.id;
  return jsonb_build_object('ok', true, 'name', v_name);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- POST /rpc/tf_logout  {token, endpoint?}  →  {ok}
-- Энэ утаснаас гарна: имэйлээр нэвтэрсэн утасны токен (tf_tokens) устана, энэ утасны мэдэгдлийн бүртгэл устана.
-- Анхны токен (tf_members.token_hash) хүний таних тэмдэг тул устахгүй, зөвхөн утсанд мартагдана.
create or replace function public.tf_logout(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_mid bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  v_mid := tf_auth(p->>'token');
  if v_mid is null then return jsonb_build_object('ok', true); end if;
  delete from tf_tokens where token_hash = tf_hash(coalesce(p->>'token', ''));
  delete from tf_push where member_id = v_mid and endpoint = coalesce(p->>'endpoint', '');
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- POST /rpc/tf_delete_account  {token}  →  {ok} | why: auth
-- Бүртгэл БҮРМӨСӨН устгана (App Store-ын шаардлага): хүний БҮХ мөр (tf_auth-ийн эцсийн мөр + moved_to-оор тэр рүү заасан хуучин
-- мөрүүд), тэдгээрийн хариулт, токен, утас, мэдэгдэл, код. Буцаах боломжгүй. Хайрт нь үлдсэн хос хэвээр (дуусаагүй бол хайрт нь
-- ганцаараа үлдэж шинэ хүн урина); хэн ч үлдээгүй хос бүрмөсөн устана.
create or replace function public.tf_delete_account(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_mid bigint; v_ids bigint[]; v_cids bigint[]; v_c bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  v_mid := tf_auth(p->>'token');
  if v_mid is null then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  with recursive chain(id) as (
    select v_mid
    union
    select m.id from tf_members m join chain ch on m.moved_to = ch.id
  ) select array_agg(id) into v_ids from chain;
  select array_agg(distinct couple_id) into v_cids from tf_members where id = any(v_ids);
  perform 1 from tf_couples where id = any(v_cids) order by id for update;
  update tf_members set moved_to = null where id = any(v_ids);
  delete from tf_push_queue where member_id = any(v_ids);
  delete from tf_push where member_id = any(v_ids);
  delete from tf_tokens where member_id = any(v_ids);
  delete from tf_email_codes where member_id = any(v_ids);
  delete from tf_answers where member_id = any(v_ids);
  delete from tf_members where id = any(v_ids);
  foreach v_c in array v_cids loop
    if exists (select 1 from tf_members where couple_id = v_c) then
      -- Хоёулаа хариулсан өдөр алга болсон: үлдсэн хүний асуулт хүлээж байна.
      update tf_couples set done_day = null where id = v_c and ended_at is null;
    else
      delete from tf_answers where couple_id = v_c;
      delete from tf_couples where id = v_c;
    end if;
  end loop;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_info  {}  →  {ok, mail}: нүүр хуудас имэйлээр нэвтрэх хэсгийг харуулах эсэх ──────
create or replace function public.tf_info(payload json)
returns jsonb language sql security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('ok', true, 'mail', tf_mail_on()) $$;

-- ── POST /rpc/tf_email_start  {token, email}  →  {ok, hint} | why: auth · off · email · same · limit · busy ──
-- Имэйл холбох код илгээнэ. Хязгаар: нэг хүн цагт 5, нэг имэйл рүү цагт 5, нэг IP-ээс цагт 20, бүгдээрээ өдөрт mail_day.
create or replace function public.tf_email_start(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v_email text; v_eh text; v_ip text;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  if p is null or jsonb_typeof(p) <> 'object' then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if not tf_mail_on() then return jsonb_build_object('ok', false, 'why', 'off'); end if;
  v_email := tf_email_norm(p->>'email');
  if v_email = '' then return jsonb_build_object('ok', false, 'why', 'email'); end if;
  v_eh := tf_email_hash(v_email);
  if m.email_hash = v_eh then return jsonb_build_object('ok', false, 'why', 'same'); end if;
  v_ip := tf_ip_hash();
  if (select count(*) from tf_email_codes where member_id = m.id and created_at > now() - interval '1 hour') >= 5
     or (select count(*) from tf_email_codes where email_hash = v_eh and created_at > now() - interval '1 hour') >= 5
     or (v_ip <> '' and (select count(*) from tf_hits where ip_hash = v_ip and kind = 'mail' and at > now() - interval '1 hour') >= 20) then
    return jsonb_build_object('ok', false, 'why', 'limit');
  end if;
  if not tf_mail_room() then return jsonb_build_object('ok', false, 'why', 'busy'); end if;
  insert into tf_hits (ip_hash, kind) values (v_ip, 'mail');
  perform tf_code_issue('link', m.id, v_email, v_ip);
  return jsonb_build_object('ok', true, 'hint', tf_email_hint(v_email));
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_email_verify  {token, code}  →  {ok, email} | why: auth · off · code · expired · tries · limit ──
-- Код зөв бол имэйл энэ хүнд холбогдоно. Тэр имэйл өөр хүнд холбогдсон байсан бол тэндээс салгана (сүүлд батласан нь ялна).
create or replace function public.tf_email_verify(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; r record; v_code text; v_ip text;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  if p is null or jsonb_typeof(p) <> 'object' then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if not tf_mail_on() then return jsonb_build_object('ok', false, 'why', 'off'); end if;
  v_code := regexp_replace(coalesce(p->>'code', ''), '\D', '', 'g');
  if v_code !~ '^[0-9]{6}$' then return jsonb_build_object('ok', false, 'why', 'code'); end if;
  v_ip := tf_ip_hash();
  if v_ip <> '' and (select count(*) from tf_hits where ip_hash = v_ip and kind = 'code' and at > now() - interval '1 hour') >= 30 then
    return jsonb_build_object('ok', false, 'why', 'limit');
  end if;
  insert into tf_hits (ip_hash, kind) values (v_ip, 'code');
  select * into r from tf_email_codes where member_id = m.id and kind = 'link' and used_at is null
   order by id desc limit 1 for update;
  if not found or r.expires_at < now() then return jsonb_build_object('ok', false, 'why', 'expired'); end if;
  if r.attempts >= 5 then return jsonb_build_object('ok', false, 'why', 'tries'); end if;
  update tf_email_codes set attempts = attempts + 1 where id = r.id;
  if r.code_hash <> tf_code_hash(r.id, v_code) then return jsonb_build_object('ok', false, 'why', 'code'); end if;
  update tf_email_codes set used_at = now(), email = null, code = null, email_keep = null where id = r.id;
  update tf_members set email_hash = null, email_hint = null, email = null where email_hash = r.email_hash and id <> m.id;
  update tf_members set email_hash = r.email_hash, email_hint = r.email_hint, email = r.email_keep where id = m.id;
  return jsonb_build_object('ok', true, 'email', r.email_hint);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_email_login  {email}  →  {ok} | why: off · email · limit · busy ──────────────
-- Бүртгэлтэй ч, шинэ ч имэйлд код илгээнэ (шинэ бол дараа нь нэрээ бичээд бүртгүүлнэ). Хариу ижил тул имэйл бүртгэлтэй
-- эсэхийг гаднаас тандах боломжгүй.
create or replace function public.tf_email_login(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_email text; v_eh text; v_ip text; v_mid bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  if p is null or jsonb_typeof(p) <> 'object' then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  if not tf_mail_on() then return jsonb_build_object('ok', false, 'why', 'off'); end if;
  v_email := tf_email_norm(p->>'email');
  if v_email = '' then return jsonb_build_object('ok', false, 'why', 'email'); end if;
  v_ip := tf_ip_hash();
  if v_ip <> '' and (select count(*) from tf_hits where ip_hash = v_ip and kind = 'mail' and at > now() - interval '1 hour') >= 20 then
    return jsonb_build_object('ok', false, 'why', 'limit');
  end if;
  insert into tf_hits (ip_hash, kind) values (v_ip, 'mail');
  v_eh := tf_email_hash(v_email);
  select id into v_mid from tf_members where email_hash = v_eh order by id desc limit 1;
  if (select count(*) from tf_email_codes where email_hash = v_eh and created_at > now() - interval '1 hour') >= 5 then
    return jsonb_build_object('ok', false, 'why', 'limit');
  end if;
  if not tf_mail_room() then return jsonb_build_object('ok', false, 'why', 'busy'); end if;
  perform tf_code_issue('login', v_mid, v_email, v_ip);
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_email_login_verify  {email, code, name?, invite?, device?, src?}  →  {ok, token, created?, existing?} ──
--    why: off · email · code · expired · tries · limit · new · gone · full
-- Код зөв бөгөөд имэйл бүртгэлтэй бол ЭНЭ утсанд шинэ токен (tf_tokens) өгнө (нэр, урилгыг үл тооно). Нэг хүнд сүүлийн 8 утас.
-- Бүртгэлгүй имэйл: нэр байхгүй бол 'new' (код ЗАРЦУУЛАГДАХГҮЙ, гэхдээ оролдлого тоологдоно; хүн нэрээ бичээд ижил кодоор дахин дуудна); нэртэй бол урилгатай
-- бол tf_join, үгүй бол tf_create-ээр хос үүсгэж имэйлийг тэр хүнд холбоно. Урилга дүүрсэн/олдохгүй бол код хэвээр үлдэнэ.
create or replace function public.tf_email_login_verify(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; r record; v_email text; v_eh text; v_code text; v_ip text; v_tok text; v_mid bigint; v_name text;
  v_inv text; res jsonb;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  if p is null or jsonb_typeof(p) <> 'object' then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  if not tf_mail_on() then return jsonb_build_object('ok', false, 'why', 'off'); end if;
  v_email := tf_email_norm(p->>'email');
  if v_email = '' then return jsonb_build_object('ok', false, 'why', 'email'); end if;
  v_code := regexp_replace(coalesce(p->>'code', ''), '\D', '', 'g');
  if v_code !~ '^[0-9]{6}$' then return jsonb_build_object('ok', false, 'why', 'code'); end if;
  v_ip := tf_ip_hash();
  if v_ip <> '' and (select count(*) from tf_hits where ip_hash = v_ip and kind = 'code' and at > now() - interval '1 hour') >= 30 then
    return jsonb_build_object('ok', false, 'why', 'limit');
  end if;
  insert into tf_hits (ip_hash, kind) values (v_ip, 'code');
  v_eh := tf_email_hash(v_email);
  select * into r from tf_email_codes where email_hash = v_eh and kind = 'login' and used_at is null
   order by id desc limit 1 for update;
  if not found or r.expires_at < now() then return jsonb_build_object('ok', false, 'why', 'expired'); end if;
  if r.attempts >= 5 then return jsonb_build_object('ok', false, 'why', 'tries'); end if;
  update tf_email_codes set attempts = attempts + 1 where id = r.id;
  if r.code_hash <> tf_code_hash(r.id, v_code) then return jsonb_build_object('ok', false, 'why', 'code'); end if;
  -- Код зөв. Энэ имэйл ОДОО холбогдсон хүн рүү нэвтэрнэ (кодыг имэйлийн эзэн л авдаг).
  select id into v_mid from tf_members where email_hash = v_eh order by id desc limit 1;
  if v_mid is null then
    v_name := tf_clean_name(p->>'name');
    if v_name = '' then return jsonb_build_object('ok', false, 'why', 'new'); end if;
    v_inv := lower(btrim(coalesce(p->>'invite', '')));
    if v_inv <> '' then
      res := tf_join(jsonb_build_object('invite', v_inv, 'name', v_name, 'device', p->>'device', 'src', p->>'src')::json);
    else
      res := tf_create(jsonb_build_object('name', v_name, 'device', p->>'device', 'src', p->>'src')::json);
    end if;
    if not coalesce((res->>'ok')::boolean, false) or coalesce(res->>'token', '') = '' then
      return jsonb_build_object('ok', false, 'why', coalesce(res->>'why', 'err'));
    end if;
    update tf_email_codes set used_at = now(), email = null, code = null, email_keep = null where id = r.id;
    update tf_members set email_hash = v_eh, email_hint = r.email_hint, email = v_email where id = tf_auth(res->>'token');
    return jsonb_build_object('ok', true, 'token', res->>'token', 'created', true);
  end if;
  update tf_email_codes set used_at = now(), email = null, code = null, email_keep = null where id = r.id;
  v_tok := tf_new_token();
  insert into tf_tokens (member_id, token_hash) values (v_mid, tf_hash(v_tok));
  delete from tf_tokens where member_id = v_mid
     and id not in (select id from tf_tokens where member_id = v_mid order by id desc limit 8);
  update tf_members set last_seen = now(), email = v_email where id = v_mid;
  return jsonb_build_object('ok', true, 'token', v_tok, 'existing', true);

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
       and m.moved_to is null
       and not exists (select 1 from tf_couples e where e.id = m.couple_id and e.ended_at is not null)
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
revoke all on function public.tf_auth(text), public.tf_mail_on(), public.tf_email_norm(text), public.tf_email_hash(text),
  public.tf_email_hint(text), public.tf_code_new(), public.tf_code_hash(bigint, text), public.tf_mail_room(),
  public.tf_code_issue(text, bigint, text, text), public.tf_streak(bigint) from public, anon, authenticated;
revoke all on function public.tf_create(json), public.tf_join(json), public.tf_state(json), public.tf_answer(json),
  public.tf_push_save(json), public.tf_push_off(json), public.tf_info(json), public.tf_email_start(json),
  public.tf_email_verify(json), public.tf_email_login(json), public.tf_email_login_verify(json), public.tf_nudge(json),
  public.tf_end(json), public.tf_restart(json), public.tf_rename(json), public.tf_logout(json), public.tf_delete_account(json) from public;
grant execute on function public.tf_create(json), public.tf_join(json), public.tf_state(json), public.tf_answer(json),
  public.tf_push_save(json), public.tf_push_off(json), public.tf_info(json), public.tf_email_start(json),
  public.tf_email_verify(json), public.tf_email_login(json), public.tf_email_login_verify(json), public.tf_nudge(json),
  public.tf_end(json), public.tf_restart(json), public.tf_rename(json), public.tf_logout(json), public.tf_delete_account(json) to anon;

revoke all on tf_couples, tf_members, tf_questions, tf_answers, tf_hits, tf_push, tf_push_queue,
  tf_config, tf_tokens, tf_email_codes from public, anon, authenticated;
revoke all on sequence tf_couples_id_seq, tf_members_id_seq, tf_hits_id_seq, tf_push_id_seq, tf_push_queue_id_seq,
  tf_tokens_id_seq, tf_email_codes_id_seq from public, anon, authenticated;


commit;

notify pgrst, 'reload schema';
