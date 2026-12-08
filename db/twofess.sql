-- ═════════════════════════════════════════════════════════════════════════
-- TWOFESS: ХОС ХОЁР НЭГ АСУУЛТАД НУУЦААР ХАРИУЛНА, ХОЁУЛАА ХАРИУЛСНЫ ДАРАА НЭЭГДЭНЭ (2026-12-07)
--
-- Урсгал: нэг нь нэрээ бичээд хос үүсгэнэ (урилгын код авна) → нөгөө нь урилгын холбоосоор нэгдэнэ.
-- Өдөр бүр нэг асуулт (Улаанбаатарын цагаар). Хоёулаа хариулсны дараа л бие биеийнхээ хариултыг харна.
-- Дараагийн асуулт хоёулаа хариулсны ДАРААГИЙН өдөр нээгдэнэ (тэр өдөр хариултаа харна; өдөр алгасвал асуулт хүлээж байна).
--
-- ХИЛ: ⛔ хүснэгт anon-д ХААЛТТАЙ, зөвхөн 4 функц нээлттэй (security definer).
--      Хүн бүр өөрийн нууц токентой (утсанд хадгална), DB-д токены sha256 л хадгалагдана.
--      Хосын хариултыг ЗӨВХӨН өөрөө хариулсан хүнд өгнө (сервер шийднэ, апп биш).
--      Хязгаар: нэг IP-ээс цагт 20 хос үүсгэх, 60 нэгдэх оролдлого.
-- ГАРААР ажиллуулна. Идемпотент. Kittera-гийн сервер:
--   ssh -i ~/.ssh/kittera root@api.kittera.com 'cd /opt/games && docker compose exec -T db psql -U games -d games -v ON_ERROR_STOP=1' < db/twofess.sql
-- Асуултууд: db/twofess_questions.sql (дараалал = pos).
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
create or replace function public.tf_advance(cid bigint)
returns void language plpgsql set search_path = public, pg_temp as $$
declare c record; n_q int;
begin
  select * into c from tf_couples where id = cid for update;
  if not found or c.done_day is null or c.done_day >= tf_today() then return; end if;
  select count(*) into n_q from tf_questions;
  if c.cur + 1 < n_q then
    update tf_couples set cur = c.cur + 1, cur_day = tf_today(), done_day = null where id = cid;
  end if;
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
    'history', v_hist
  );
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_answer  {token, pos, a}  →  {ok} | why: auth · late · done · len ──
create or replace function public.tf_answer(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; v_a text; v_pos int;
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
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

revoke all on function public.tf_today(), public.tf_ip_hash(), public.tf_hash(text), public.tf_new_token(),
  public.tf_clean_name(text), public.tf_advance(bigint) from public, anon, authenticated;
revoke all on function public.tf_dev(text), public.tf_src(text) from public, anon, authenticated;
revoke all on function public.tf_create(json), public.tf_join(json), public.tf_state(json), public.tf_answer(json) from public;
grant execute on function public.tf_create(json), public.tf_join(json), public.tf_state(json), public.tf_answer(json) to anon;
revoke all on tf_couples, tf_members, tf_questions, tf_answers, tf_hits from public, anon, authenticated;
revoke all on sequence tf_couples_id_seq, tf_members_id_seq, tf_hits_id_seq from public, anon, authenticated;

commit;

notify pgrst, 'reload schema';
