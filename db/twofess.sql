-- ═════════════════════════════════════════════════════════════════════════
-- TWOFESS: ХОС ХОЁР НЭГ АСУУЛТАД НУУЦААР ХАРИУЛНА, ХОЁУЛАА ХАРИУЛСНЫ ДАРАА НЭЭГДЭНЭ (2026-12-07)
--
-- Урсгал: нэг нь нэрээ бичээд хос үүсгэнэ (урилгын код авна) → нөгөө нь урилгын холбоосоор нэгдэнэ.
-- Өдөр бүр нэг асуулт (Улаанбаатарын цагаар). Хоёулаа хариулсны дараа л бие биеийнхээ хариултыг харна.
-- Дараагийн асуулт хоёулаа хариулсны ДАРААГИЙН өдөр нээгдэнэ (тэр өдөр хариултаа харна; өдөр алгасвал асуулт хүлээж байна).
--
-- ХИЛ: ⛔ хүснэгт anon-д ХААЛТТАЙ, зөвхөн доорх функцүүд (security definer) нээлттэй: tf_create, tf_join, tf_state, tf_answer,
--      tf_push_save, tf_push_off, tf_info, tf_email_start, tf_email_verify, tf_email_login, tf_email_login_verify, tf_nudge,
--      tf_end, tf_restart, tf_rename, tf_logout, tf_delete_account,
--      tf_react, tf_comment, tf_more, tf_pack, tf_pack_answer, tf_quiz_answer, tf_test_save, tf_date, tf_date_done, tf_anniv,
--      tf_social_start, tf_social_finish, tf_answer_edit, tf_skip, tf_notify_set, tf_repair, tf_depth, tf_media_put,
--      tf_who_answer, tf_week_set, tf_tips, tf_avatar_put, tf_avatar_get (2026-12-10),
--      tf_media_get, tf_memories, tf_memory_add, tf_memory_del, tf_invited, tf_profile, tf_mood, tf_meet, tf_visit, tf_love, tf_test_fit, tf_test_guess. Бүрэн жагсаалт = файлын
--      төгсгөлийн grant мөр (тэнд нэмээгүй функц anon-д нээгдэхгүй).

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
-- Google-ээр нэвтрэх (2026-12-08): tf_social_start → `push` ажилтан Google-ээс шалгана → tf_social_finish. Доорх хэсгийг үз.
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
-- notify_hour = өдөр бүрийн асуулт ирэх цаг (гишүүний tz цагийн бүсээр, анх УБ), daily_sent = тэр өдрийн мэдэгдэл явсан (давтахгүй).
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

-- ── Хонх (2026-12-09, CEO «апп дотор хонх, сүүлд болсон зүйлс харагдана»): хайртын үйлдэл бүр хүлээн авагчид мөр болно.
-- Утасны мэдэгдэл асаагаагүй хүн ч энд харна (мэдэгдлийг төрлөөр унтраасан ч хонхонд үлдэнэ). 60 хоног хадгална.
-- go = товшиход хаашаа: today · us · mem · dates · quiz · test · pack:<id> · k:<хариултын түлхүүр>.
create table if not exists tf_notes (
  id          bigserial primary key,
  member_id   bigint not null references tf_members(id) on delete cascade,
  kind        text not null default '',
  body        text not null,
  go          text not null default 'today',
  created_at  timestamptz not null default now(),
  seen_at     timestamptz
);
create index if not exists tf_notes_member_idx on tf_notes (member_id, id desc);
-- Хоёр төлөв (Paired-ийн хонх уншсан/уншаагүйг ялгадаггүй гэсэн гомдлоос): seen_at = хонхыг нээсэн (тоо арилна),
-- read_at = мөрийг товшсон эсвэл «Бүгдийг уншсан» (тод харагдахаа болино). Хариулахад «чиний ээлж» мөрүүд өөрөө уншсан болно.
alter table tf_notes add column if not exists read_at timestamptz;
-- «Энэ удаа өнжье» (аудит 2026-12-09): хувийн сонголт, шалтгаан явахгүй. Өнжсөн хүнд хайртынх нь хариулт НЭЭГДЭХГҮЙ,
-- сэтгэл хөдлөл, сэтгэгдэл, медиа хаалттай. Өдөр дууссанд (дараалал) тоологдоно.
alter table tf_answers add column if not exists pass boolean not null default false;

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

-- ── Тоглох, хамтдаа (2026-12-08, CEO «бүгдийг нь нэм»: Paired, Agapé-тэй өрсөлдөх функцууд) ──────────
-- Хариулт дээр сэтгэл хөдлөл (tf_reacts) ба сэтгэгдэл (tf_comments): ЗӨВХӨН хоёулаа хариулсан асуултад.
--   k = асуултын түлхүүр: 'd<pos>' өдөр бүрийн асуулт, 'p<багц>.<n>' багцын асуулт.
-- Асуултын багц (tf_packs, tf_pack_q, tf_pack_a): дурын дарааллаар, хоёулаа хариулсны дараа нээгдэнэ. free = төлбөргүй
--   (одоохондоо бүгд үнэгүй; төлбөр хийх үед л шалгана).
-- «Хэр сайн мэдэх вэ?» (tf_quiz_q, tf_quiz_a): өөрийн хариулт + хайртынхаа хариултыг таана. Өдөрт 5 асуулт (хүн бүр).
-- Хайрын хэлний тест (tf_test_a): 30 (хуучин 15) сонголтын түүхий хариулт. Дүнг апп бодно (асуулт, ангилал апп-д).
--   Дахин бөглөхөд өмнөх хариулт prev, prev_at-д үлдэнэ (апп өөрчлөлтийг харуулна).
-- Болзооны санаа (tf_dates, tf_dates_done): хоёулаа «хиймээр байна» гэвэл тохирно (хайртынх тохиртол нууц). Санаа апп-д, энд дугаар л.
-- Ой (tf_couples.anniv): хамт байж эхэлсэн өдөр (хосын аль нэг нь тавина).
alter table tf_couples add column if not exists anniv date;
alter table tf_couples add column if not exists skip_day date;
alter table tf_members add column if not exists notify_off text[] not null default '{}';  -- унтраасан мэдэгдлийн төрөл (2026-12-09)
-- Асуултын гүн (2026-12-09, Lovewick-ийн хэрэглэгчид хүсдэг): асуулт 1 хөнгөн · 2 дунд · 3 гүн; хос 1–3 (3 = бүгд).
alter table tf_questions add column if not exists depth smallint not null default 2;
alter table tf_couples add column if not exists depth smallint not null default 3;
-- Тасарсан дарааллыг нөхсөн өдөр (2026-12-09, Paired/Couple Joy-д төлбөртэй, бидэнд сард нэг удаа үнэгүй).
create table if not exists tf_streak_fix (
  couple_id  bigint not null references tf_couples(id) on delete cascade,
  day        date not null,
  created_at timestamptz not null default now(),
  primary key (couple_id, day)
);
-- Зураг, дуу хоолой (2026-12-09, Couple Joy, Agapé-д бий): өдрийн асуултын хариулт ба дурсамжид. Файл DB дотор (≤ 700 KB),
-- нийтийн холбоосгүй: ЗӨВХӨН хосын гишүүн токеноороо tf_media_get-ээр авна (хайртын хариултынх зөвхөн өөрөө хариулсны дараа).
create table if not exists tf_media (
  id         bigserial primary key,
  couple_id  bigint not null references tf_couples(id) on delete cascade,
  member_id  bigint not null references tf_members(id) on delete cascade,
  kind       text not null check (kind in ('photo', 'voice')),
  mime       text not null check (mime ~ '^(image/jpeg|audio/(webm|mp4|ogg|aac|mpeg))(;[ a-z0-9=.,-]*)?$'),
  data       bytea not null check (octet_length(data) between 100 and 700000),
  created_at timestamptz not null default now()
);
create index if not exists tf_media_member_idx on tf_media (member_id, created_at);
alter table tf_answers add column if not exists media_id bigint references tf_media(id) on delete set null;
-- Дурсамжийн цагийн хэлхээ (2026-12-09, Paired Timeline, Agapé-д бий): огноо, гарчиг, тэмдэглэл, зураг. Хоёулаа харна.
create table if not exists tf_memories (
  id         bigserial primary key,
  couple_id  bigint not null references tf_couples(id) on delete cascade,
  member_id  bigint references tf_members(id) on delete set null,
  day        date not null,
  title      text not null check (char_length(title) between 1 and 120),
  note       text not null default '' check (char_length(note) <= 1000),
  media_id   bigint references tf_media(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists tf_memories_couple_idx on tf_memories (couple_id, day desc);
-- Урилга (2026-12-09): хайртаа урих холбоосыг анх илгээсэн/хуулсан цаг (удирдлагын шилжилтийн самбар), урилгын сануулга
-- (push) нэг л удаа: хайрт 24 цагийн дотор нэгдээгүй бол.
alter table tf_couples add column if not exists invite_sent_at timestamptz;
alter table tf_couples add column if not exists invite_reminded date;
-- Хосын тухай (2026-12-09): хэр удаан хамт (асуултын гүний анхны тохиргоо), хамт амьдардаг эсэх (хамт амьдардаг хосын асуулт
-- тусдаа амьдардаг хост очихгүй, хол зайтай бол уулзалт хүртэлх тоолуур). Хоосон = мэдэгдэхгүй (бүх асуулт).
alter table tf_couples add column if not exists together text check (together in ('lt1', '1to3', '3to10', '10p'));
alter table tf_couples add column if not exists living text check (living in ('together', 'near', 'far'));
alter table tf_couples add column if not exists meet_on date;           -- дараагийн уулзалт (холын зайн хос)
alter table tf_questions add column if not exists cohab boolean not null default false;  -- хамт амьдардаг хосод л
-- Өдрийн сэтгэл санаа (2026-12-09, Paired, Couple Joy-д бий): хүн бүр өдөрт нэг (сольж болно), хайрт нь шууд харна.
create table if not exists tf_moods (
  member_id  bigint not null references tf_members(id) on delete cascade,
  couple_id  bigint not null references tf_couples(id) on delete cascade,
  day        date not null,
  mood       text not null check (mood in ('happy', 'love', 'calm', 'tired', 'sad', 'worried', 'angry', 'sick')),
  created_at timestamptz not null default now(),
  primary key (member_id, day)
);
-- Улирлын багц (2026-12-09): 'MM-DD..MM-DD' хугацаанд эсвэл 'anniv' = хосын ой ойртоход апп дээр онцлогдоно.
alter table tf_packs add column if not exists season text;
-- Бүртгүүлэхээс өмнөх алхам (2026-12-09): нэвтрээгүй хүн нүүр/урилгын хуудсанд орсон (home, join), асуултад хариулсан (try,
-- joinans). Утасны санамсаргүй дугаар (tf_members.device-тэй ижил) бүрд төрөл бүрийн ЭХНИЙ удаа л. Нэр, IP, хариулт хадгалахгүй.
-- Удирдлагын шилжилтийн самбарт «сайтад орсон → хариулсан → бүртгүүлсэн» (бүртгэл = ижил device-тэй tf_members).
create table if not exists tf_visits (
  device     text not null,
  kind       text not null check (kind in ('home', 'try', 'join', 'joinans', 'share')),
  src        text not null default '',
  at         timestamptz not null default now(),
  primary key (device, kind)
);
-- 2026-12-09: 'share' = хуваалцах зургийг илгээсэн/татсан төхөөрөмж (нэг удаа). src 'share' = хуваалцсан холбоосоор (?s=share) ирсэн.
alter table tf_visits drop constraint if exists tf_visits_kind_check;
alter table tf_visits add constraint tf_visits_kind_check check (kind in ('home', 'try', 'join', 'joinans', 'share'));           -- «Өөр асуулт»: өдөрт нэг удаа (2026-12-08)
alter table tf_members add column if not exists ping_at timestamptz;      -- сэтгэл хөдлөл, сэтгэгдлийн мэдэгдэл (2 минутад нэг)
alter table tf_members add column if not exists play_push_at timestamptz; -- 2026-12-10-нөөс ашиглахгүй (tf_play_note)

create table if not exists tf_reacts (
  member_id   bigint not null references tf_members(id),
  couple_id   bigint not null references tf_couples(id),
  k           text not null,
  emoji       text not null,
  created_at  timestamptz not null default now(),
  primary key (member_id, k)
);
create index if not exists tf_reacts_couple_idx on tf_reacts (couple_id, k);

create table if not exists tf_comments (
  id          bigserial primary key,
  couple_id   bigint not null references tf_couples(id),
  member_id   bigint not null references tf_members(id),
  k           text not null,
  body        text not null,
  created_at  timestamptz not null default now(),
  constraint tf_comments_len_chk check (char_length(body) between 1 and 300)
);
create index if not exists tf_comments_couple_idx on tf_comments (couple_id, k, id);

create table if not exists tf_packs (
  id     text primary key,
  title  text not null,
  descr  text not null default '',
  emoji  text not null default '',
  sort   integer not null default 0,
  free   boolean not null default true,
  constraint tf_packs_id_chk check (id ~ '^[a-z0-9_]{2,20}$')
);
create table if not exists tf_pack_q (
  pack  text not null references tf_packs(id),
  n     integer not null,
  q     text not null,
  primary key (pack, n),
  constraint tf_pack_q_len_chk check (char_length(q) between 8 and 200)
);
create table if not exists tf_pack_a (
  member_id   bigint not null references tf_members(id),
  couple_id   bigint not null references tf_couples(id),
  pack        text not null,
  n           integer not null,
  a           text not null,
  created_at  timestamptz not null default now(),
  primary key (member_id, pack, n),
  constraint tf_pack_a_len_chk check (char_length(a) between 1 and 500)
);
create index if not exists tf_pack_a_couple_idx on tf_pack_a (couple_id, pack, n);

create table if not exists tf_quiz_q (
  n     integer primary key,
  q     text not null,
  opts  jsonb not null,
  constraint tf_quiz_q_chk check (jsonb_typeof(opts) = 'array' and jsonb_array_length(opts) between 2 and 4)
);
create table if not exists tf_quiz_a (
  member_id   bigint not null references tf_members(id),
  couple_id   bigint not null references tf_couples(id),
  n           integer not null,
  self        smallint not null,
  guess       smallint not null,
  created_at  timestamptz not null default now(),
  primary key (member_id, n)
);
create index if not exists tf_quiz_a_couple_idx on tf_quiz_a (couple_id, n);

create table if not exists tf_test_a (
  member_id   bigint not null references tf_members(id),
  couple_id   bigint not null references tf_couples(id),
  test        text not null,
  ans         jsonb not null,
  created_at  timestamptz not null default now(),
  primary key (member_id, test)
);
alter table tf_test_a add column if not exists prev jsonb;
alter table tf_test_a add column if not exists prev_at timestamptz;
-- 2026-12-09: «Энэ дүн чамд таарч байна уу?» (fit: 1 тийм, 2 хэсэгчлэн, 3 үгүй; дахин бөглөхөд цэвэрлэгдэнэ),
--   хайртынхаа хамгийн хүчтэй хэлийг таасан нь (guess: хэлний дугаар 0-4). Тест зөв ажиллаж буйг удирдлага эдгээрээр хэмжинэ.
alter table tf_test_a add column if not exists fit smallint;
alter table tf_test_a add column if not exists guess smallint;

create table if not exists tf_dates (
  member_id   bigint not null references tf_members(id),
  couple_id   bigint not null references tf_couples(id),
  idea        integer not null,
  created_at  timestamptz not null default now(),
  primary key (member_id, idea)
);
create index if not exists tf_dates_couple_idx on tf_dates (couple_id, idea);
create table if not exists tf_dates_done (
  couple_id   bigint not null references tf_couples(id),
  idea        integer not null,
  at          timestamptz not null default now(),
  primary key (couple_id, idea)
);

-- ── «Хэн нь илүү?», 7 хоногийн даалгавар, зөвлөмж, хувийн зураг (2026-12-10, CEO «1 2 4 хий») ──────────────
-- live = бүх хэрэглэгчид харагдана. Шинэ агуулга live = false-оор орж ЗӨВХӨН туршилтын хост (is_test) харагдана,
-- CEO асуултын doc-оос баталсны дараа true болгоно (tf_sees). Хариулт, дараалал n-д холбогдсон: n-ийг СОЛИХГҮЙ.
alter table tf_packs   add column if not exists live boolean not null default true;
alter table tf_quiz_q  add column if not exists live boolean not null default true;
alter table tf_members add column if not exists avatar text;                          -- 160px JPEG data URL (≤ 15000 тэмдэгт)
alter table tf_members add column if not exists avatar_v integer not null default 0;  -- солих бүрд нэмэгдэнэ (апп кэшээ шинэчилнэ)
create table if not exists tf_who_q (
  n          integer primary key,
  q          text not null,
  live       boolean not null default true,
  edited_at  timestamptz,
  constraint tf_who_q_len_chk check (char_length(q) between 8 and 200)
);
create table if not exists tf_who_a (
  member_id   bigint not null references tf_members(id),
  couple_id   bigint not null references tf_couples(id),
  n           integer not null,
  pick        smallint not null check (pick in (0, 1)),   -- 0 = би, 1 = хайрт минь
  created_at  timestamptz not null default now(),
  primary key (member_id, n)
);
create table if not exists tf_week_ch (
  n          integer primary key,
  e          text not null default '',
  t          text not null,
  b          text not null,
  live       boolean not null default true,
  edited_at  timestamptz,
  constraint tf_week_ch_len_chk check (char_length(t) between 2 and 60 and char_length(b) between 8 and 400)
);
create table if not exists tf_week (          -- хосод оногдсон даалгавар: wk = тэр долоо хоногийн Даваа (УБ)
  couple_id  bigint not null references tf_couples(id),
  n          integer not null,
  wk         date not null,
  skipped    boolean not null default false,  -- «Өөр даалгавар» (долоо хоногт нэг)
  at         timestamptz not null default now(),
  primary key (couple_id, n)
);
create table if not exists tf_week_done (
  couple_id  bigint not null references tf_couples(id),
  n          integer not null,
  member_id  bigint not null references tf_members(id),
  at         timestamptz not null default now(),
  primary key (couple_id, n, member_id)
);
create table if not exists tf_tips (
  n          integer primary key,
  topic      text not null,
  t          text not null,
  b          text not null,
  live       boolean not null default true,
  edited_at  timestamptz,
  constraint tf_tips_len_chk check (char_length(t) between 2 and 80 and char_length(b) between 8 and 800)
);
-- Англи хэл (2026-12-18): хүн бүрийн хэл (апп tf_state-д lang илгээж шинэчилнэ), зөвлөмжийн англи хувилбар.
alter table tf_members add column if not exists lang text not null default 'mn';
-- Утасны цагийн бүс (2026-12-18): өдрийн асуулт гадаад хүнд өөрийнх нь цагаар ирнэ. Апп tf_state-ээр илгээнэ.
alter table tf_members add column if not exists tz text not null default 'Asia/Ulaanbaatar';
alter table tf_members drop constraint if exists tf_members_lang_chk;
alter table tf_members add constraint tf_members_lang_chk check (lang in ('mn', 'en'));
alter table tf_tips add column if not exists topic_en text;
alter table tf_tips add column if not exists t_en text;
alter table tf_tips add column if not exists b_en text;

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
-- Дараагийн асуулт: хосын сонгосон гүнээс хэтрэхгүй (depth). null = асуулт дууссан.
create or replace function public.tf_next_pos(cid bigint)
returns int language sql stable set search_path = public, pg_temp as $$
  select min(q.pos) from tf_questions q join tf_couples c on c.id = cid
   where q.pos > c.cur and q.depth <= c.depth and (not q.cohab or c.living is null or c.living = 'together') $$;

create or replace function public.tf_advance_on(cid bigint, v_day date)
returns void language plpgsql set search_path = public, pg_temp as $$
declare c record; v_next int;
begin
  select * into c from tf_couples where id = cid for update;
  if not found or c.done_day is null or c.done_day >= v_day then return; end if;
  v_next := tf_next_pos(cid);
  if v_next is not null then
    update tf_couples set cur = v_next, cur_day = v_day, done_day = null where id = cid;
  end if;
end $$;

create or replace function public.tf_advance(cid bigint)
returns void language sql set search_path = public, pg_temp as $$ select tf_advance_on(cid, tf_today()) $$;

-- Дараалсан өдөр (2026-12-08): хоёулаа хариулж дуусгасан өдрүүд (хоёр дахь хариултын УБ огноо). streak = өчигдөр эсвэл
-- өнөөдрөөр төгссөн дараалсан өдрийн тоо (өчигдөр хүртэл байвал өнөөдөр хараахан тасраагүй), best = хамгийн урт, today = өнөөдөр дууссан.
-- Хамгаалалт (2026-12-08, Duolingo шиг): дараалал 7, 14, 21… болох бүрд нэг хамгаалалт (хамгийн ихдээ 2). Нэг өдөр алгасвал
--   хамгаалалт өөрөө зарцуулагдаж дараалал тасрахгүй (алгассан өдөр тоологдохгүй). Хоёр өдөр дараалан алгасвал тасарна.
--   freezes = одоо байгаа хамгаалалт, pending = өчигдөр алгассан (өнөөдөр хариулбал хамгаалалт зарцуулагдана),
--   saved = хамгийн сүүлийн алгасалтыг хамгаалалт нөхсөн (өнөөдөр эсвэл өчигдөр).
drop function if exists public.tf_streak(bigint);
create or replace function public.tf_streak(cid bigint, out streak int, out best int, out today boolean,
  out freezes int, out pending boolean, out saved boolean)
language plpgsql stable set search_path = public, pg_temp as $$
declare d date; prev date; cnt int := 0; fz int := 0; used boolean := false; v_today date := tf_today();
begin
  streak := 0; best := 0; today := false; freezes := 0; pending := false; saved := false;
  for d in
    select x.day from (
      select (max(a.created_at) at time zone 'Asia/Ulaanbaatar')::date as day
        from tf_answers a where a.couple_id = cid
       group by a.pos having count(*) = 2
      union
      select f.day from tf_streak_fix f where f.couple_id = cid
    ) x order by 1
  loop
    if prev is null then cnt := 1; used := false;
    elsif d = prev + 1 then cnt := cnt + 1; used := false;
    elsif d = prev + 2 and fz > 0 then fz := fz - 1; cnt := cnt + 1; used := true;
    else cnt := 1; fz := 0; used := false;
    end if;
    if cnt % 7 = 0 and fz < 2 then fz := fz + 1; end if;
    best := greatest(best, cnt);
    prev := d;
  end loop;
  if prev is null then return; end if;
  -- Бүх асуултад хоёулаа хариулсан (шинэ асуулт алга): дараалал тасрахгүй, шинэ асуулт нэмэгдэтэл цаг зогсоно (2026-12-08 засвар).
  if exists (select 1 from tf_couples c where c.id = cid and c.done_day is not null) and tf_next_pos(cid) is null then
    v_today := least(v_today, prev);
  end if;
  today := prev = v_today;
  if prev >= v_today - 1 then
    streak := cnt; freezes := fz; saved := used;
  elsif prev = v_today - 2 and fz > 0 then
    streak := cnt; freezes := fz; pending := true;
  end if;
end $$;

-- Төрөлтэй мэдэгдэл (2026-12-09, Paired шиг төрлөөр унтраана): daily · answer · nudge · social · play · streak.
-- Нэгдсэн, хос дууссан, бүртгэл устгасан гэх мэт чухал мэдэгдэл төрөлгүй (2 аргументтай хувилбар) тул үргэлж очно.
create or replace function public.tf_push_enqueue(v_member bigint, v_body text, v_kind text)
returns void language plpgsql set search_path = public, pg_temp as $$
begin
  if v_member is null or exists (select 1 from tf_members where id = v_member and v_kind = any(notify_off)) then return; end if;
  perform tf_push_enqueue(v_member, v_body);
end $$;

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

-- Хайртын үйлдлийг хонхонд бичээд утасны мэдэгдэл дараалуулна (төрлөөр унтраасан бол зөвхөн хонхонд).
-- ⛔ Хайртад очих бүх мэдэгдлийг ЭНЭ функцээр: tf_push_enqueue-г шууд дуудвал хонхонд гарахгүй.
-- v_push = түгжээтэй дэлгэцэд гарах бичвэр (аудит 2026-12-09): сэтгэл санаа, дурсамжийн гарчиг гэх мэт хувийн агуулгыг
-- утасны мэдэгдэлд оруулахгүй, зөвхөн апп доторх хонхонд (PIN-ээр хамгаалагдана). Байхгүй бол v_body.
-- Хайртын мэдэгдлийг англи хэлтэй гишүүнд англиар (2026-12-18, CEO «Монгол болон англи хэл хоёулангоор нь»).
-- Эхний таарсан хэв загвараар орчуулна; таарахгүй бол эх бичвэр хэвээр (апп доторх хонхонд клиент орчуулна).
create or replace function public.tf_en_note(t text) returns text language plpgsql immutable set search_path = public, pg_temp as $$
declare r record; v text;
begin
  if t is null or t !~ '[А-Яа-яЁёӨөҮү]' then return t; end if;
  for r in select * from (values
    (1, '^(.+?) чамтай нэгдлээ\. Өнөөдрийн асуулт хүлээж байна\.$', '\1 joined you. Today''s question is waiting.'),
    (2, '^Та хоёр ([0-9]+) өдөр дараалан хариуллаа 🔥 Нэг өдөр алгасахад дараалал тасрахгүй\.$', 'You two answered \1 days in a row 🔥 Skipping one day won''t break your streak.'),
    (3, '^Та хоёр ([0-9]+) өдөр дараалан хариуллаа 🔥$', 'You two answered \1 days in a row 🔥'),
    (4, '^(.+?) өнөөдрийн асуултыг өнжлөө\.$', '\1 skipped today''s question.'),
    (5, '^(.+?) хариуллаа\. Та хоёрын хариулт нээгдлээ\.$', '\1 answered. Your answers are open.'),
    (6, '^(.+?) хариуллаа\. Одоо чиний ээлж\.$', '\1 answered. Your turn now.'),
    (7, '^(.+?) хариуллаа\.$', '\1 answered.'),
    (8, '^(.+?) шинэ дурсамж нэмлээ: (.*)$', '\1 added a new memory: \2'),
    (9, '^(.+?) шинэ дурсамж нэмлээ\.$', '\1 added a new memory.'),
    (10, '^(.+?) сэтгэл санаагаа хуваалцлаа: (.*)$', '\1 shared their mood: \2'),
    (11, '^(.+?) сэтгэл санаагаа хуваалцлаа\.$', '\1 shared their mood.'),
    (12, '^(.+?) дараагийн уулзалтын өдрийг тэмдэглэлээ: (.*)$', '\1 set the date of your next meeting: \2'),
    (13, '^(.+?) дараагийн уулзалтын өдрийг тэмдэглэлээ\.$', '\1 set the date of your next meeting.'),
    (14, '^(.+?) дарааллыг сэргээлээ 🔥 Одоо ([0-9]+) өдөр дараалан хариулж байна\.$', '\1 restored your streak 🔥 You''re now at \2 days in a row.'),
    (15, '^(.+?) өнөөдрийн асуултыг санууллаа\.$', '\1 reminded you about today''s question.'),
    (16, '^(.+?) хосоо дуусгалаа\. Хүсвэл шинэ хос эхлүүлж болно\.$', '\1 ended your pair. You can start a new one if you like.'),
    (17, '^(.+?) бүртгэлээ устгасан\. Хүсвэл шинэ хос эхлүүлж болно\.$', '\1 deleted their account. You can start a new pair if you like.'),
    (18, '^(.+?) чиний хариултад (.+?) дарлаа\.$', '\1 reacted \2 to your answer.'),
    (19, '^(.+?) хариултын доор сэтгэгдэл бичлээ\.$', '\1 commented on an answer.'),
    (20, '^(.+?) «(.*)» багцын нэг асуултад хариуллаа\. Та хоёрын хариулт нээгдлээ\.$', '\1 answered a question in the «\2» pack. Your answers are open.'),
    (21, '^(.+?) «(.*)» багцын нэг асуултад хариуллаа\. Чиний ээлж\.$', '\1 answered a question in the «\2» pack. Your turn.'),
    (22, '^(.+?) «Хэр сайн мэдэх вэ\?» тоглолоо\. Тааврын дүн гарлаа\.$', '\1 played «How well do you know me?». The results are in.'),
    (23, '^(.+?) «Хэр сайн мэдэх вэ\?» тоглолоо\. Чиний ээлж\.$', '\1 played «How well do you know me?». Your turn.'),
    (24, '^(.+?) «Хэн нь илүү\?» тоглолоо\. Та хоёрын сонголт нээгдлээ\.$', '\1 played «Who''s more likely?». Your picks are open.'),
    (25, '^(.+?) «Хэн нь илүү\?» тоглолоо\. Чиний ээлж\.$', '\1 played «Who''s more likely?». Your turn.'),
    (26, '^(.+?) «(.*)» даалгаврыг хийлээ гэж тэмдэглэлээ\. Та хоёр энэ долоо хоногийн даалгаврыг биелүүллээ\.$', '\1 marked «\2» as done. You two finished this week''s challenge.'),
    (27, '^(.+?) «(.*)» даалгаврыг хийлээ гэж тэмдэглэлээ\. Чи ч хийгээд тэмдэглээрэй\.$', '\1 marked «\2» as done. Do it too and mark it.'),
    (28, '^(.+?) хайрын хэлний тест бөглөлөө\. Та хоёрын тестийн дүн гарлаа\.$', '\1 took the love language test. Your results are in.'),
    (29, '^(.+?) хайрын хэлний тест бөглөлөө\. Хүсвэл чи ч тестээ бөглөж болно\.$', '\1 took the love language test. You can take it too if you like.'),
    (30, '^(.+?) чиний хайрын хэлийг тааж үзлээ\. «Хамтдаа» хэсэгт хараарай\.$', '\1 guessed your love language. Have a look in «Together».'),
    (31, '^Та хоёр ижил болзооны санаа сонгожээ\.$', 'You two picked the same date idea.'),
    (32, '^(.+?) болзооны санаа сонголоо\. Хүсвэл чи ч таалагдсан санаагаа сонгож болно\.$', '\1 picked a date idea. You can pick the ones you like too.'),
    (33, '^Хамт эхлэх бол хайртаа урь\.$', 'Invite your partner to start together.'),
    (35, '^Тавтай морил! Хайрт чинь нэгдэхэд энд мэдэгдэл гарна\.$', 'Welcome! You''ll see a notice here when your partner joins.'),
    (36, '^Тавтай морил! Шинэ хариулт, дурсамжийн мэдэгдэл энд гарна\.$', 'Welcome! New answers and memories will show up here.'),
    (34, '^Хайрт чинь хараахан нэгдээгүй байна\. Хүсвэл урилгаа дахин илгээ\.$', 'Your partner hasn''t joined yet. You can send the invite again.')
  ) as x(n, rx, rep) order by n loop
    if t ~ r.rx then v := regexp_replace(t, r.rx, r.rep); exit; end if;
  end loop;
  if v is null then return t; end if;
  v := replace(v, 'Хайрт чинь', 'Your partner');
  v := replace(replace(replace(replace(v, '😊 Сайхан', '😊 Happy'), '🥰 Хайртай', '🥰 In love'), '😌 Тайван', '😌 Calm'), '😴 Ядарсан', '😴 Tired');
  v := replace(replace(replace(replace(v, '😔 Гунигтай', '😔 Sad'), '😟 Санаа зовсон', '😟 Worried'), '😤 Бухимдсан', '😤 Upset'), '🤒 Өвчтэй', '🤒 Unwell');
  return v;
end $$;

drop function if exists public.tf_note(bigint, text, text, text);
create or replace function public.tf_note(v_member bigint, v_body text, v_kind text, v_go text default 'today', v_push text default null)
returns void language plpgsql set search_path = public, pg_temp as $$
declare v_en boolean;
begin
  if v_member is null then return; end if;
  select lang = 'en' into v_en from tf_members where id = v_member;
  if coalesce(v_en, false) then v_body := tf_en_note(v_body); v_push := tf_en_note(v_push); end if;
  begin
    insert into tf_notes (member_id, kind, body, go) values (v_member, coalesce(v_kind, ''), left(v_body, 200), coalesce(nullif(v_go, ''), 'today'));
  exception when others then null;
  end;
  perform tf_push_enqueue(v_member, coalesce(v_push, v_body), v_kind);
end $$;

-- Тоглоомын мэдэгдэл (багц, «Хэр сайн мэдэх вэ?», «Хэн нь илүү?»): ТОГЛООМ БҮРД хайртад цагт нэг (go-ийн эхний хэсгээр: pack,
-- quiz, who). Өмнө нь бүх тоглоомд НЭГ хязгаар (tf_members.play_push_at) байсан тул багцын мэдэгдлийн дараах цагт «Хэн нь илүү?»
-- тоглосныг хайрт нь огт мэддэггүй байв (2026-12-10, CEO «нөгөө хүндээ харагдахгүй»). Хязгаарласан мэдэгдэл хойшлохгүй, ирэхгүй.
create or replace function public.tf_play_note(v_to bigint, v_body text, v_go text)
returns void language plpgsql set search_path = public, pg_temp as $$
begin
  if v_to is null then return; end if;
  if exists (select 1 from tf_notes where member_id = v_to and kind = 'play'
              and split_part(go, ':', 1) = split_part(v_go, ':', 1) and created_at > now() - interval '1 hour') then
    return;
  end if;
  perform tf_note(v_to, v_body, 'play', v_go);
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

-- Хосын нөгөө хүн (байхгүй бол null).
create or replace function public.tf_partner(mid bigint)
returns bigint language sql stable set search_path = public, pg_temp as $$
  select o.id from tf_members m join tf_members o on o.couple_id = m.couple_id and o.id <> m.id
   where m.id = mid order by o.id limit 1 $$;

-- Агуулга харагдах эсэх: live, эсвэл туршилтын хос (шинэ агуулгыг CEO батлахаас өмнө тест хосоор шалгана).
create or replace function public.tf_sees(cid bigint, v_live boolean)
returns boolean language sql stable set search_path = public, pg_temp as $$
  select coalesce(v_live, false) or coalesce((select is_test from tf_couples where id = cid), false) $$;

-- «Хэр сайн мэдэх вэ?» (өдөрт 5), «Хэн нь илүү?» (өдөрт 10)-ийн өнөөдрийн үлдэгдэл (2026-12-25, CEO «хоёуланд нь ижил гараагүй»).
-- Өдрийн хязгаар ХОСООР: хос өнөөдөр v_day ШИНЭ асуулт нээнэ (хэн нь ч түрүүлж хариулсан). Хайртын хариулчихсан асуултад хязгааргүй
-- хариулна. Өмнө нь хүн бүрд тусдаа тоолдог байсан тул нэг өдөр алгассан хүн үргэлж нэг өдрөөр хоцорч, хоёр хүнд өөр асуулт гардаг байв.
-- left_n = хайртын хүлээж буй + шинээр нээж болох, open_n = шинээр нээж болох, mine_n = өнөөдөр өөрөө хариулсан.
create or replace function public.tf_play_left(v_game text, mid bigint, pid bigint, v_day int, out left_n int, out open_n int, out mine_n int)
language sql stable set search_path = public, pg_temp as $$
  with a as (
    select member_id, n, (created_at at time zone 'Asia/Ulaanbaatar')::date as d from tf_who_a where v_game = 'who' and member_id in (mid, pid)
    union all
    select member_id, n, (created_at at time zone 'Asia/Ulaanbaatar')::date from tf_quiz_a where v_game = 'quiz' and member_id in (mid, pid)
  ), q as (
    select n, min(d) as first_d, bool_or(member_id = mid) as mine from a group by n
  ), t as (
    select count(*) filter (where not mine)::int as wait, greatest(0, v_day - count(*) filter (where first_d = tf_today()))::int as fresh from q
  )
  select t.wait + t.fresh, t.fresh, (select count(*) from a where member_id = mid and d = tf_today())::int from t $$;

-- Энэ долоо хоногийн даалгавар: оноогоогүй бол дараагийнхыг оноож хадгална (долоо хоногийн дотор солигдохгүй).
create or replace function public.tf_week_pick(cid bigint)
returns integer language plpgsql set search_path = public, pg_temp as $$
declare v_wk date := date_trunc('week', tf_today())::date; v_n int;
begin
  select n into v_n from tf_week where couple_id = cid and wk = v_wk and not skipped order by at desc limit 1;
  if v_n is not null then return v_n; end if;
  select q.n into v_n from tf_week_ch q
   where tf_sees(cid, q.live) and not exists (select 1 from tf_week w where w.couple_id = cid and w.n = q.n)
   order by q.n limit 1;
  if v_n is null then return null; end if;
  insert into tf_week (couple_id, n, wk) values (cid, v_n, v_wk) on conflict do nothing;
  return v_n;
end $$;

-- Асуулт хоёулаа хариулсан (нээгдсэн) эсэх. k = 'd<pos>' эсвэл 'p<багц>.<n>'. Сэтгэл хөдлөл, сэтгэгдэл ЗӨВХӨН нээгдсэнд.
create or replace function public.tf_k_open(cid bigint, p_k text)
returns boolean language sql stable set search_path = public, pg_temp as $$
  select case
    when p_k ~ '^d[0-9]{1,5}$' then
      (select count(*) from tf_answers where couple_id = cid and pos = substr(p_k, 2)::int and not pass) = 2
    when p_k ~ '^p[a-z0-9_]{2,20}[.][0-9]{1,4}$' then
      (select count(*) from tf_pack_a where couple_id = cid and pack = split_part(substr(p_k, 2), '.', 1)
          and n = split_part(p_k, '.', 2)::int) = 2
    else false end $$;

-- Нээгдсэн асуултын сэтгэл хөдлөл, сэтгэгдэл: {r_me, r_them, c: [{me, b, at}]}.
create or replace function public.tf_k_extra(cid bigint, me bigint, p_k text)
returns jsonb language sql stable set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'r_me', (select emoji from tf_reacts where member_id = me and k = p_k),
    'r_them', (select emoji from tf_reacts where couple_id = cid and member_id <> me and k = p_k limit 1),
    'c', coalesce((select jsonb_agg(jsonb_build_object('me', member_id = me, 'b', body,
            'at', to_char(created_at at time zone 'Asia/Ulaanbaatar', 'MM.DD HH24:MI')) order by id)
          from tf_comments where couple_id = cid and k = p_k), '[]'::jsonb)) $$;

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
-- Бүртгэлгүй имэйл рүү (v_new) явах код нийтийн тооноос mail_keep (30)-ийг ҮЛДЭЭНЭ (2026-12-08): хэн нэгэн санамсаргүй
-- хаягаар тоог дүүргэсэн ч бүртгэлтэй хүмүүс нэвтэрч чадна.
drop function if exists public.tf_mail_room();
create or replace function public.tf_mail_room(v_new boolean default false)
returns boolean language sql stable set search_path = public, pg_temp as $$
  with x as (select coalesce((select value::int from tf_config where key = 'mail_day'), 90) as cap,
                    coalesce((select value::int from tf_config where key = 'mail_keep'), 30) as keep)
  select (select count(*) from tf_email_codes where created_at > now() - interval '24 hours') < x.cap
     and (not v_new or (select count(*) from tf_email_codes where created_at > now() - interval '24 hours' and member_id is null)
                        < greatest(x.cap - x.keep, 0))
    from x $$;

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
  select case when coalesce(x,'') in ('direct','facebook','messenger','instagram','tiktok','youtube','google','kittera','share','other') then x else '' end $$;

-- ── PostgREST: POST /rpc/tf_create  {name}  →  {ok, token, invite} ──────────
create or replace function public.tf_create(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_name text; v_hash text; v_inv text; v_tok text; v_cid bigint; v_mid bigint; i int;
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
  insert into tf_members (couple_id, name, token_hash, device, src, lang) values (v_cid, v_name, tf_hash(v_tok), tf_dev(p->>'device'), tf_src(p->>'src'), case when p->>'lang' = 'en' then 'en' else 'mn' end)
    returning id into v_mid;
  -- Хонх хоосон байхгүй (2026-12-09): эхний мөр нь юу энд гарахыг тайлбарлана.
  insert into tf_notes (member_id, kind, body, go)
    values (v_mid, 'system', case when p->>'lang' = 'en' then tf_en_note('Тавтай морил! Хайрт чинь нэгдэхэд энд мэдэгдэл гарна.') else 'Тавтай морил! Хайрт чинь нэгдэхэд энд мэдэгдэл гарна.' end, 'today');
  return jsonb_build_object('ok', true, 'token', v_tok, 'invite', v_inv);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_join  {invite, name}  →  {ok, token} | why: gone · full · limit ──
create or replace function public.tf_join(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_name text; v_hash text; v_inv text; v_tok text; c record; n int; v_mid bigint;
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
    -- Нэр бичихээс өмнө урилга хүчинтэй эсэхийг шалгаж, урьсан хүний нэр, одоогийн асуултыг ({n} = урьсан хүн) буцаана:
    -- урилгаар орсон хүн бүртгүүлэхээсээ өмнө хариулна (2026-12-09). Урьсан хүний ХАРИУЛТ биш, хариулсан эсэх л.
    return jsonb_build_object('ok', true, 'check', true,
      'from', (select name from tf_members where couple_id = c.id order by id limit 1),
      'pos', c.cur,
      'q', replace(tf_qtext(c.cur, p->>'lang'), '{n}', coalesce((select name from tf_members where couple_id = c.id order by id limit 1), tf_nobody(p->>'lang'))),
      'answered', exists (select 1 from tf_answers a where a.couple_id = c.id and a.pos = c.cur));
  end if;
  v_tok := tf_new_token();
  insert into tf_members (couple_id, name, token_hash, device, src, lang) values (c.id, v_name, tf_hash(v_tok), tf_dev(p->>'device'), tf_src(p->>'src'), case when p->>'lang' = 'en' then 'en' else 'mn' end)
    returning id into v_mid;
  insert into tf_notes (member_id, kind, body, go)
    values (v_mid, 'system', case when p->>'lang' = 'en' then tf_en_note('Тавтай морил! Шинэ хариулт, дурсамжийн мэдэгдэл энд гарна.') else 'Тавтай морил! Шинэ хариулт, дурсамжийн мэдэгдэл энд гарна.' end, 'today');
  perform tf_note((select id from tf_members where couple_id = c.id and id <> v_mid order by id limit 1),
                          v_name || ' чамтай нэгдлээ. Өнөөдрийн асуулт хүлээж байна.', 'join', 'today');
  return jsonb_build_object('ok', true, 'token', v_tok);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;


-- Асуултын бичвэр хүний хэлээр (2026-12-18): англи хувилбар байхгүй бол монголоор.
create or replace function public.tf_qtext(qpos int, lng text)
returns text language sql stable security definer set search_path = public, pg_temp as $$
  select case when lng = 'en' then coalesce(q_en, q) else q end from tf_questions where pos = qpos $$;
-- Хайрт нэгдээгүй үеийн {n}.
create or replace function public.tf_nobody(lng text)
returns text language sql immutable as $$ select case when lng = 'en' then 'your partner' else 'хайрт чинь' end $$;

-- Өмнөх асуултын мөрүүд (аудит 2026-12-09): before-оос өмнөх, хамгийн шинэ нь эхэнд, lim ширхэг. Хоёулаа хариулсан нь л.
-- Өнжсөн асуулт: миний өнжсөнд хайртынх нээгдэхгүй (theirs = null), сэтгэгдэл хаалттай (tf_k_extra-г дуудахгүй).
create or replace function public.tf_hist_rows(cid bigint, me bigint, pid bigint, before int, lim int)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  -- plpgsql: tf_media_ref доор тодорхойлогддог тул шинэ суулгацад биеийг үүсгэх үед шалгахгүй.
  return (select coalesce(jsonb_agg(jsonb_build_object('pos', x.pos, 'q', case when (select lang from tf_members where id = me) = 'en' then coalesce(q.q_en, q.q) else q.q end, 'mine', x.mine, 'theirs', x.theirs, 'at', x.at,
           'mm', tf_media_ref(x.mm), 'tm', tf_media_ref(x.tm),
           'x', case when not x.np then tf_k_extra(cid, me, 'd' || x.pos) end, 'pass', x.np) order by x.pos desc), '[]'::jsonb)
    from (
      select a1.pos, a1.a as mine, case when a1.pass then null else a2.a end as theirs, greatest(a1.created_at, a2.created_at) as at,
             a1.media_id as mm, case when a1.pass then null else a2.media_id end as tm, a1.pass or a2.pass as np
        from tf_answers a1
        join tf_answers a2 on a2.pos = a1.pos and a2.member_id = pid and a2.couple_id = cid
       where a1.member_id = me and a1.couple_id = cid and a1.pos < before
       order by a1.pos desc limit greatest(1, least(lim, 50))
    ) x join tf_questions q on q.pos = x.pos);
end $$;

-- ── POST /rpc/tf_history  {token, before}  →  {ok, items, more} | {ok:false, why: auth|ended} ──
create or replace function public.tf_history(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; v_pid bigint; v_before int; v_items jsonb;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  select * into c from tf_couples where id = m.couple_id;
  if c.ended_at is not null then return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  select id into v_pid from tf_members where couple_id = c.id and id <> m.id order by id limit 1;
  v_before := least(c.cur, case when (p->>'before') ~ '^[0-9]{1,6}$' then (p->>'before')::int else c.cur end);
  v_items := tf_hist_rows(c.id, m.id, v_pid, v_before, 30);
  return jsonb_build_object('ok', true, 'items', v_items,
    'more', jsonb_array_length(v_items) = 30 and tf_hist_rows(c.id, m.id, v_pid, (v_items->29->>'pos')::int, 1) <> '[]'::jsonb);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_state  {token}  →  хос, өнөөдрийн асуулт, түүх ───────────────
create or replace function public.tf_state(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; partner record; v_q text; mine text; theirs text; v_hist jsonb; n_q int; sk record;
  v_mpass boolean; v_tpass boolean;
  v_mm bigint; v_tm bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  update tf_members set last_seen = now() where id = m.id;
  -- Апп хэлээ илгээнэ (2026-12-18): өөр бол хадгална, мэдэгдэл, зөвлөмж тэр хэлээр.
  if p->>'lang' in ('mn', 'en') and p->>'lang' <> m.lang then
    update tf_members set lang = p->>'lang' where id = m.id;
    m.lang := p->>'lang';
  end if;
  if coalesce(p->>'tz', '') ~ '^[A-Za-z_]+(/[A-Za-z0-9_+-]+){0,2}$' and p->>'tz' <> m.tz
     and exists (select 1 from pg_timezone_names where name = p->>'tz') then
    update tf_members set tz = p->>'tz' where id = m.id;
  end if;
  perform tf_advance(m.couple_id);
  select * into c from tf_couples where id = m.couple_id;
  select * into partner from tf_members where couple_id = c.id and id <> m.id order by id limit 1;
  -- Хос дууссан: асуулт, хариулт, түүх ӨГӨХГҮЙ (Paired шиг хуучин хамтрагчийн хариулт харагдахгүй). Шинэ хос = tf_restart.
  if c.ended_at is not null then
    return jsonb_build_object('ok', true, 'ended', true, 'ended_me', c.ended_by = m.id, 'me', m.name, 'partner', partner.name,
      'hour', m.notify_hour, 'push', exists (select 1 from tf_push where member_id = m.id),
      'mail', tf_mail_on(), 'email', m.email_hint);
  end if;
  v_q := tf_qtext(c.cur, m.lang);
  select count(*) into n_q from tf_questions;
  select a, media_id, pass into mine, v_mm, v_mpass from tf_answers where member_id = m.id and pos = c.cur;
  if partner.id is not null then
    select a, media_id, pass into theirs, v_tm, v_tpass from tf_answers where member_id = partner.id and pos = c.cur;
  end if;
  v_mpass := coalesce(v_mpass, false); v_tpass := coalesce(v_tpass, false);
  -- Өмнөх асуултууд: зөвхөн хоёулаа хариулсан нь, сүүлийн 30 (аудит 2026-12-09). Цаашхыг tf_history хэсэгчлэн өгнө.
  v_hist := tf_hist_rows(c.id, m.id, partner.id, c.cur, 30);
  select * into sk from tf_streak(c.id);
  return jsonb_build_object(
    'ok', true,
    'me', m.name,
    'partner', partner.name,
    'invite', case when partner.id is null then c.invite end,
    'day', (select count(*) from (select pos from tf_answers where couple_id = c.id and pos < c.cur group by pos having count(*) = 2) x) + 1,
    'total', n_q,
    'q', v_q,
    'pos', c.cur,
    'mine', mine,
    'theirs_done', theirs is not null,
    'theirs', case when mine is not null and not v_mpass then theirs end,
    'mine_pass', v_mpass,
    'theirs_pass', case when mine is not null then v_tpass end,
    'mine_media', tf_media_ref(v_mm),
    'theirs_media', case when mine is not null and not v_mpass then tf_media_ref(v_tm) end,
    'last', tf_next_pos(c.id) is null,
    'depth', c.depth,
    -- Хуанли (2026-12-09): сүүлийн 5 долоо хоногт хэн хариулсан (m чи, t хайрт), хоёулаа дуусгасан өдөр (done), нөхсөн өдөр (fix).
    'cal', (select coalesce(jsonb_agg(jsonb_build_object('d', to_char(x.day, 'YYYY-MM-DD'), 'm', coalesce(x.me, false), 't', coalesce(x.they, false))
              order by x.day), '[]'::jsonb) from (
              select (a.created_at at time zone 'Asia/Ulaanbaatar')::date as day, bool_or(a.member_id = m.id) as me,
                     bool_or(a.member_id = partner.id) as they
                from tf_answers a where a.couple_id = c.id and a.created_at > now() - interval '40 days' group by 1) x),
    'cal_done', (select coalesce(jsonb_agg(jsonb_build_object('d', to_char(y.day, 'YYYY-MM-DD'), 'f', y.fix) order by y.day), '[]'::jsonb) from (
              select day, bool_and(fix) as fix from (
                select (max(a.created_at) at time zone 'Asia/Ulaanbaatar')::date as day, false as fix
                  from tf_answers a where a.couple_id = c.id group by a.pos having count(*) = 2
                union all
                select f.day, true from tf_streak_fix f where f.couple_id = c.id) z
               where day > tf_today() - 40 group by day) y),
    'repair', case when partner.id is null then 0 else coalesce(array_length(tf_repair_plan(c.id), 1), 0) end,
    'skip_ok', c.skip_day is distinct from tf_today(),
    'history', v_hist,
    'hist_more', jsonb_array_length(v_hist) = 30 and tf_hist_rows(c.id, m.id, partner.id, (v_hist->29->>'pos')::int, 1) <> '[]'::jsonb,
    'hour', m.notify_hour,
    'notify_off', to_jsonb(m.notify_off),
    'push', exists (select 1 from tf_push where member_id = m.id),
    'mail', tf_mail_on(),
    'email', m.email_hint,
    'since', to_char((c.created_at at time zone 'Asia/Ulaanbaatar')::date, 'YYYY-MM-DD'),
    'answered', (select count(*) from (select pos from tf_answers where couple_id = c.id group by pos having count(*) = 2) x),
    'streak', sk.streak,
    'best', sk.best,
    'streak_today', sk.today,
    'freezes', sk.freezes,
    'freeze_pending', sk.pending,
    'freeze_saved', sk.saved,
    'k', 'd' || c.cur,
    'x', case when mine is not null and theirs is not null and not v_mpass and not v_tpass then tf_k_extra(c.id, m.id, 'd' || c.cur) end,
    'anniv', to_char(c.anniv, 'YYYY-MM-DD'),
    'together', c.together,
    'living', c.living,
    'meet', case when c.meet_on >= tf_today() then to_char(c.meet_on, 'YYYY-MM-DD') end,
    'mood_me', (select mood from tf_moods where member_id = m.id and day = tf_today()),
    'mood_them', (select mood from tf_moods where member_id = partner.id and day = tf_today()),
    -- Урилга хүлээж буй хүнд сануулга: хос үүсгэснээс хойш хэдэн цаг болсон.
    'alone_h', case when partner.id is null then floor(extract(epoch from now() - c.created_at) / 3600)::int end,
    -- Баярын багц (2026-12-09): апп хугацаа нь болсныг өнөөдрийн дэлгэц дээр онцолно.
    'seasons', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 't', k.title, 'e', k.emoji, 's', k.season) order by k.sort), '[]'::jsonb)
                  from tf_packs k where k.season is not null),
    -- Хонхны уншаагүй тоо (2026-12-09).
    'bell', (select count(*) from tf_notes n where n.member_id = m.id and n.seen_at is null and n.created_at > now() - interval '60 days'),
    -- «Тоглох», «Хамтдаа» таб дээрх тоо: хайрт чинь хийчихээд чамайг хүлээж буй зүйл.
    'todo', jsonb_build_object(
      'quiz', case when partner.id is null then 0 else (select count(*) from tf_quiz_a b where b.member_id = partner.id
                and not exists (select 1 from tf_quiz_a a where a.member_id = m.id and a.n = b.n)) end,
      'pack', case when partner.id is null then 0 else (select count(*) from tf_pack_a b where b.member_id = partner.id
                and not exists (select 1 from tf_pack_a a where a.member_id = m.id and a.pack = b.pack and a.n = b.n)) end,
      'test', case when partner.id is null then 0 else (select count(*) from tf_test_a b where b.member_id = partner.id
                and not exists (select 1 from tf_test_a a where a.member_id = m.id and a.test = b.test)) end,
      'who', case when partner.id is null then 0 else (select count(*) from tf_who_a b where b.member_id = partner.id
                and not exists (select 1 from tf_who_a a where a.member_id = m.id and a.n = b.n)) end),
    'partner_push', partner.id is not null and exists (select 1 from tf_push where member_id = partner.id)
                    and not ('nudge' = any(partner.notify_off)),
    'nudge_in', greatest(0, ceil(extract(epoch from (m.nudged_at + interval '4 hours' - now())) / 60))::int
  ) || jsonb_build_object(   -- ⛔ jsonb_build_object 100 аргументаас хэтэрч болохгүй: шинэ түлхүүрийг энд нэм.
    -- Хувийн зураг (2026-12-10): зөвхөн хувилбар, зургийг апп tf_avatar_get-ээр нэг удаа татаж хадгална.
    'av', jsonb_build_object('me', case when m.avatar is not null then m.avatar_v else 0 end,
                             'them', case when partner.avatar is not null then partner.avatar_v else 0 end)
  );
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_answer  {token, pos, a}  →  {ok} | why: auth · late · done · len ──
create or replace function public.tf_answer(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; v_a text; v_pos int; v_partner bigint; sk record; v_id bigint; v_media bigint; v_kind text;
  v_pass boolean;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  -- Хосын мөрийг түгжинэ: хоёулаа зэрэг хариулсан ч done_day заавал тавигдана.
  select * into c from tf_couples where id = m.couple_id for update;
  if c.ended_at is not null then return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  v_pos := case when (p->>'pos') ~ '^[0-9]{1,5}$' then (p->>'pos')::int else -1 end;
  if v_pos <> c.cur then return jsonb_build_object('ok', false, 'why', 'late'); end if;
  v_pass := coalesce(p->>'pass', '') = 'true';
  v_a := case when v_pass then '🙈 Өнжсөн' else btrim(coalesce(p->>'a', '')) end;
  -- Зураг, дуу хоолой: өөрийн байршуулсан, хаана ч хэрэглэгдээгүй медиа л.
  if not v_pass and (p->>'media') ~ '^[0-9]{1,18}$' then
    select id, kind into v_media, v_kind from tf_media x where x.id = (p->>'media')::bigint and x.member_id = m.id and x.couple_id = c.id
       and not exists (select 1 from tf_answers y where y.media_id = x.id) and not exists (select 1 from tf_memories y where y.media_id = x.id);
    if v_media is null then return jsonb_build_object('ok', false, 'why', 'media'); end if;
    if v_a = '' then v_a := case v_kind when 'photo' then '📷 Зураг' else '🎤 Дуу хоолой' end; end if;
  end if;
  if char_length(v_a) < 1 or char_length(v_a) > 500 then return jsonb_build_object('ok', false, 'why', 'len'); end if;
  if exists (select 1 from tf_answers where member_id = m.id and pos = v_pos) then
    return jsonb_build_object('ok', false, 'why', 'done');
  end if;
  insert into tf_answers (member_id, couple_id, pos, a, media_id, pass) values (m.id, c.id, v_pos, v_a, v_media, v_pass);
  -- Хариулсан тул «хариуллаа, одоо чиний ээлж», «хүлээж байна», «өнөөдрийн асуулт» мөрүүд хонхонд хуучирлаа.
  update tf_notes set read_at = now(), seen_at = coalesce(seen_at, now())
   where member_id = m.id and kind in ('answer', 'nudge', 'daily') and read_at is null;
  if (select count(*) from tf_answers where couple_id = c.id and pos = v_pos) = 2 then
    update tf_couples set done_day = tf_today() where id = c.id and done_day is null;
    -- Дараалсан өдрийн шагнал (2026-12-08): 3, 7, 14… өдөрт хоёуланд нь мэдэгдэл.
    select * into sk from tf_streak(c.id);
    if sk.today and sk.streak in (3, 7, 14, 21, 30, 50, 75, 100, 150, 200, 300, 365, 500, 1000) then
      for v_id in select id from tf_members where couple_id = c.id loop
        perform tf_note(v_id, 'Та хоёр ' || sk.streak || ' өдөр дараалан хариуллаа 🔥' ||
          case when sk.streak % 7 = 0 and sk.freezes > 0 then ' Нэг өдөр алгасахад дараалал тасрахгүй.' else '' end, 'streak', 'today');
      end loop;
    end if;
  end if;
  -- Хайртад: тэр аль хэдийн хариулсан бол хариултууд нээгдлээ, эс бөгөөс түүний ээлж. Хариултын бичвэр мэдэгдэлд ОРОХГҮЙ.
  select id into v_partner from tf_members where couple_id = c.id and id <> m.id order by id limit 1;
  if v_partner is not null then
    perform tf_note(v_partner, m.name || case
      when v_pass then ' өнөөдрийн асуултыг өнжлөө.'
      when exists (select 1 from tf_answers where member_id = v_partner and pos = v_pos and not pass)
      then ' хариуллаа. Та хоёрын хариулт нээгдлээ.'
      when exists (select 1 from tf_answers where member_id = v_partner and pos = v_pos) then ' хариуллаа.'
      else ' хариуллаа. Одоо чиний ээлж.' end, 'answer', 'today');
  end if;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_answer_edit  {token, pos, a}  →  {ok} | {ok:false, why: auth|ended|late|none|theirs|len} ──────────
-- Хариултаа засах (2026-12-08, Paired-д бий): хайрт нь хараахан хариулаагүй үед л (хайртынхаа хариултыг хараад өөрчлөхгүй).
create or replace function public.tf_answer_edit(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; v_pos int; v_a text;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  select * into c from tf_couples where id = m.couple_id for update;
  if c.ended_at is not null then return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  v_pos := case when (p->>'pos') ~ '^[0-9]{1,5}$' then (p->>'pos')::int else -1 end;
  if v_pos <> c.cur then return jsonb_build_object('ok', false, 'why', 'late'); end if;
  v_a := btrim(coalesce(p->>'a', ''));
  if char_length(v_a) < 1 or char_length(v_a) > 500 then return jsonb_build_object('ok', false, 'why', 'len'); end if;
  if not exists (select 1 from tf_answers where member_id = m.id and pos = v_pos and not pass) then
    return jsonb_build_object('ok', false, 'why', 'none');
  end if;
  if exists (select 1 from tf_answers where couple_id = c.id and pos = v_pos and member_id <> m.id) then
    return jsonb_build_object('ok', false, 'why', 'theirs');
  end if;
  update tf_answers set a = v_a where member_id = m.id and pos = v_pos;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_notify_set  {token, off: [daily|answer|nudge|social|play|streak]}  →  {ok, off} ──────────
create or replace function public.tf_notify_set(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_mid bigint; v_off text[];
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  v_mid := tf_auth(p->>'token');
  if v_mid is null then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if jsonb_typeof(p->'off') is distinct from 'array' then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  select coalesce(array_agg(distinct x order by x), '{}') into v_off
    from jsonb_array_elements_text(p->'off') x where x in ('daily', 'answer', 'nudge', 'social', 'play', 'streak');
  update tf_members set notify_off = v_off where id = v_mid;
  return jsonb_build_object('ok', true, 'off', to_jsonb(v_off));
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- Медиагийн товч мэдээлэл (агуулгагүй): {id, k}. Агуулгыг tf_media_get эрх шалгаж өгнө.
create or replace function public.tf_media_ref(v_id bigint)
returns jsonb language sql stable set search_path = public, pg_temp as $$
  select case when v_id is null then null else (select jsonb_build_object('id', id, 'k', kind) from tf_media where id = v_id) end $$;

-- ── POST /rpc/tf_media_put  {token, kind: photo|voice, mime, b64}  →  {ok, id} ──────────
-- Caddy энэ замд 1 MB хүртэл зөвшөөрнө (бусад rpc 16 KB). Нэг хүн өдөрт 30 файл.
create or replace function public.tf_media_put(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; v_data bytea; v_id bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  select * into c from tf_couples where id = m.couple_id;
  if c.ended_at is not null then return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  if coalesce(p->>'kind', '') not in ('photo', 'voice') then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  if (select count(*) from tf_media where member_id = m.id and created_at > now() - interval '1 day') >= 30 then
    return jsonb_build_object('ok', false, 'why', 'limit');
  end if;
  begin v_data := decode(coalesce(p->>'b64', ''), 'base64'); exception when others then return jsonb_build_object('ok', false, 'why', 'bad'); end;
  if octet_length(v_data) > 700000 then return jsonb_build_object('ok', false, 'why', 'big'); end if;
  if octet_length(v_data) < 100 then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  if (p->>'kind' = 'photo') <> (coalesce(p->>'mime', '') like 'image/%') then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  insert into tf_media (couple_id, member_id, kind, mime, data) values (c.id, m.id, p->>'kind', lower(p->>'mime'), v_data) returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
exception when check_violation then
  return jsonb_build_object('ok', false, 'why', 'bad');
when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_media_get  {token, id}  →  {ok, kind, mime, b64} | {ok:false, why: auth|gone} ──────────
-- Эрх: өөрийнх · хосын дурсамжийнх · хайртын хариултынх ЗӨВХӨН тэр асуултад өөрөө хариулсны дараа. Дууссан хосынх үгүй.
create or replace function public.tf_media_get(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; x record;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if coalesce(p->>'id', '') !~ '^[0-9]{1,18}$' then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
  select t.* into x from tf_media t join tf_couples c on c.id = t.couple_id
   where t.id = (p->>'id')::bigint and t.couple_id = m.couple_id and c.ended_at is null;
  if not found then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
  if x.member_id <> m.id
     and not exists (select 1 from tf_memories y where y.media_id = x.id and y.couple_id = m.couple_id)
     and not exists (select 1 from tf_answers a join tf_answers b on b.pos = a.pos and b.member_id = m.id and not b.pass
                      where a.media_id = x.id and a.couple_id = m.couple_id) then
    return jsonb_build_object('ok', false, 'why', 'gone');
  end if;
  return jsonb_build_object('ok', true, 'kind', x.kind, 'mime', x.mime, 'b64', translate(encode(x.data, 'base64'), E'\n', ''));
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── Дурсамж: tf_memories {token} → {ok, list} · tf_memory_add {token, day, title, note?, media?} · tf_memory_del {token, id} ──
create or replace function public.tf_memories(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  return jsonb_build_object('ok', true, 'list', (select coalesce(jsonb_agg(jsonb_build_object('id', y.id, 'day', to_char(y.day, 'YYYY-MM-DD'),
      'title', y.title, 'note', y.note, 'mine', y.member_id = m.id, 'media', tf_media_ref(y.media_id)) order by y.day desc, y.id desc), '[]'::jsonb)
    from (select * from tf_memories where couple_id = m.couple_id order by day desc, id desc limit 200) y));
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

create or replace function public.tf_memory_add(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; v_day date; v_t text; v_n text; v_media bigint; v_partner bigint; v_id bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  select * into c from tf_couples where id = m.couple_id;
  if c.ended_at is not null then return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  begin v_day := (p->>'day')::date; exception when others then v_day := null; end;
  if v_day is null or v_day < date '1950-01-01' or v_day > tf_today() then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  v_t := btrim(regexp_replace(coalesce(p->>'title', ''), '\s+', ' ', 'g'));
  v_n := btrim(coalesce(p->>'note', ''));
  if char_length(v_t) < 1 or char_length(v_t) > 120 or char_length(v_n) > 1000 then return jsonb_build_object('ok', false, 'why', 'len'); end if;
  if (select count(*) from tf_memories where couple_id = c.id) >= 500 then return jsonb_build_object('ok', false, 'why', 'limit'); end if;
  if (p->>'media') ~ '^[0-9]{1,18}$' then
    select id into v_media from tf_media x where x.id = (p->>'media')::bigint and x.member_id = m.id and x.kind = 'photo'
       and not exists (select 1 from tf_answers y where y.media_id = x.id) and not exists (select 1 from tf_memories y where y.media_id = x.id);
    if v_media is null then return jsonb_build_object('ok', false, 'why', 'media'); end if;
  end if;
  insert into tf_memories (couple_id, member_id, day, title, note, media_id) values (c.id, m.id, v_day, v_t, v_n, v_media) returning id into v_id;
  select id into v_partner from tf_members where couple_id = c.id and id <> m.id order by id limit 1;
  perform tf_note(v_partner, m.name || ' шинэ дурсамж нэмлээ: ' || left(v_t, 60), 'social', 'mem', m.name || ' шинэ дурсамж нэмлээ.');
  return jsonb_build_object('ok', true, 'id', v_id);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

create or replace function public.tf_memory_del(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_mid bigint; v_media bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  v_mid := tf_auth(p->>'token');
  if v_mid is null then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if coalesce(p->>'id', '') !~ '^[0-9]{1,18}$' then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
  delete from tf_memories where id = (p->>'id')::bigint and member_id = v_mid returning media_id into v_media;
  if not found then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
  delete from tf_media where id = v_media;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_invited  {token}  →  {ok}: урилгын холбоосыг илгээсэн, хуулсан (удирдлагын шилжилтийн самбарт) ──
create or replace function public.tf_invited(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_mid bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  v_mid := tf_auth(p->>'token');
  if v_mid is null then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  update tf_couples set invite_sent_at = now()
   where id = (select couple_id from tf_members where id = v_mid) and invite_sent_at is null and ended_at is null;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_profile  {token, together?, living?}  →  {ok, depth} | why: auth · ended · bad ──
-- Хосын аль нэг нь бөглөнө. Анх «1 жил хүрэхгүй» гэвэл асуултын гүн «Дунд» болно (хүн өөрөө сольж болно).
create or replace function public.tf_profile(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; v_t text; v_l text;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  select * into c from tf_couples where id = m.couple_id for update;
  if c.ended_at is not null then return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  v_t := nullif(p->>'together', ''); v_l := nullif(p->>'living', '');
  if v_t is not null and v_t not in ('lt1', '1to3', '3to10', '10p') then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  if v_l is not null and v_l not in ('together', 'near', 'far') then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  if v_t is null and v_l is null then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  update tf_couples set together = coalesce(v_t, together), living = coalesce(v_l, living),
         depth = case when c.together is null and v_t = 'lt1' and depth = 3 then 2 else depth end
   where id = c.id returning depth into c.depth;
  return jsonb_build_object('ok', true, 'depth', c.depth);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_mood  {token, mood}  →  {ok} | why: auth · ended · bad ──
-- Өдөрт нэг, сольж болно. Хайрт нь өдрийн анхных дээр л мэдэгдэл авна (солиход дахин ирэхгүй).
create or replace function public.tf_mood(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v_mood text; v_new boolean; v_partner bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  v_mood := coalesce(p->>'mood', '');
  if v_mood not in ('happy', 'love', 'calm', 'tired', 'sad', 'worried', 'angry', 'sick') then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  v_new := not exists (select 1 from tf_moods where member_id = m.id and day = tf_today());
  insert into tf_moods (member_id, couple_id, day, mood) values (m.id, m.couple_id, tf_today(), v_mood)
    on conflict (member_id, day) do update set mood = excluded.mood, created_at = now();
  if v_new then
    select id into v_partner from tf_members where couple_id = m.couple_id and id <> m.id order by id limit 1;
    perform tf_note(v_partner, m.name || ' сэтгэл санаагаа хуваалцлаа: ' || case v_mood
      when 'happy' then '😊 Сайхан' when 'love' then '🥰 Хайртай' when 'calm' then '😌 Тайван' when 'tired' then '😴 Ядарсан'
      when 'sad' then '😔 Гунигтай' when 'worried' then '😟 Санаа зовсон' when 'angry' then '😤 Бухимдсан' else '🤒 Өвчтэй' end, 'social', 'today',
      m.name || ' сэтгэл санаагаа хуваалцлаа.');
  end if;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_meet  {token, day | null}  →  {ok, meet} | why: auth · ended · bad ──
-- Дараагийн уулзалтын өдөр (өнөөдрөөс 2 жил дотор). null = арилгана. Хайрт нь мэдэгдэл авна.
create or replace function public.tf_meet(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v_day date; v_partner bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  if nullif(p->>'day', '') is not null then
    begin v_day := (p->>'day')::date; exception when others then v_day := null; end;
    if v_day is null or v_day < tf_today() or v_day > tf_today() + 730 then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  end if;
  update tf_couples set meet_on = v_day where id = m.couple_id;
  if v_day is not null then
    select id into v_partner from tf_members where couple_id = m.couple_id and id <> m.id order by id limit 1;
    perform tf_note(v_partner, m.name || ' дараагийн уулзалтын өдрийг тэмдэглэлээ: ' || to_char(v_day, 'YYYY.MM.DD'), 'social', 'us',
      m.name || ' дараагийн уулзалтын өдрийг тэмдэглэлээ.');
  end if;
  return jsonb_build_object('ok', true, 'meet', to_char(v_day, 'YYYY-MM-DD'));
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- Тасарсан дарааллыг нөхөх төлөвлөгөө: нөхөх өдрүүд эсвэл null. Нөхцөл: сүүлийн 30 хоногт нөхөөгүй, өмнөх дараалал ≥ 2 өдөр,
-- 10 хоногийн дотор тасарсан, 1–3 өдөр алгассан, хамгаалалт аль хэдийн нөхөөгүй.
create or replace function public.tf_repair_plan(cid bigint)
returns date[] language plpgsql stable set search_path = public, pg_temp as $$
declare v_today date := tf_today(); ds date[]; s date; p date; i int; n int; L int := 0; pl int; sk record;
begin
  if exists (select 1 from tf_streak_fix where couple_id = cid and created_at > now() - interval '30 days') then return null; end if;
  select array_agg(x.day order by x.day desc) into ds from (
    select (max(a.created_at) at time zone 'Asia/Ulaanbaatar')::date as day
      from tf_answers a where a.couple_id = cid group by a.pos having count(*) = 2
    union
    select f.day from tf_streak_fix f where f.couple_id = cid) x where x.day <= v_today;
  if ds is null then return null; end if;
  n := array_length(ds, 1); i := 1;
  if ds[1] >= v_today - 1 then
    s := ds[1]; L := 1;
    while i < n and ds[i + 1] = ds[i] - 1 loop i := i + 1; s := ds[i]; L := L + 1; end loop;
    i := i + 1;
  else
    s := v_today;
  end if;
  if i > n then return null; end if;
  p := ds[i];
  if s - p - 1 < 1 or s - p - 1 > 3 or p < v_today - 10 then return null; end if;
  pl := 1;
  while i < n and ds[i + 1] = ds[i] - 1 loop i := i + 1; pl := pl + 1; end loop;
  if pl < 2 then return null; end if;
  select * into sk from tf_streak(cid);
  if sk.streak > L then return null; end if;
  return array(select d::date from generate_series(p + 1, s - 1, interval '1 day') d);
end $$;

-- ── POST /rpc/tf_repair  {token}  →  {ok, streak} | {ok:false, why: auth|ended|alone|none} ──────────
create or replace function public.tf_repair(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; v_days date[]; v_partner bigint; sk record;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  select * into c from tf_couples where id = m.couple_id for update;
  if c.ended_at is not null then return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  select id into v_partner from tf_members where couple_id = c.id and id <> m.id order by id limit 1;
  if v_partner is null then return jsonb_build_object('ok', false, 'why', 'alone'); end if;
  v_days := tf_repair_plan(c.id);
  if v_days is null then return jsonb_build_object('ok', false, 'why', 'none'); end if;
  insert into tf_streak_fix (couple_id, day) select c.id, unnest(v_days) on conflict do nothing;
  select * into sk from tf_streak(c.id);
  perform tf_note(v_partner, m.name || ' дарааллыг сэргээлээ 🔥 Одоо ' || sk.streak || ' өдөр дараалан хариулж байна.', 'streak', 'today');
  return jsonb_build_object('ok', true, 'streak', sk.streak);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_depth  {token, depth: 1|2|3}  →  {ok, depth} ──────────
-- Хэн ч өөрчилж болно. Одоогийн асуулт шинэ хязгаараас гүн бөгөөд хэн ч хариулаагүй бол тохирох дараагийнхаар солино.
create or replace function public.tf_depth(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; v_d int; v_next int;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  v_d := case when (p->>'depth') in ('1', '2', '3') then (p->>'depth')::int else 0 end;
  if v_d = 0 then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  select * into c from tf_couples where id = m.couple_id for update;
  if c.ended_at is not null then return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  update tf_couples set depth = v_d where id = c.id;
  if (select depth from tf_questions where pos = c.cur) > v_d and c.done_day is null
     and not exists (select 1 from tf_answers where couple_id = c.id and pos = c.cur) then
    select min(pos) into v_next from tf_questions where pos > c.cur and depth <= v_d;
    if v_next is not null then update tf_couples set cur = v_next where id = c.id; end if;
  end if;
  return jsonb_build_object('ok', true, 'depth', v_d);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_skip  {token, pos}  →  {ok} | {ok:false, why: auth|ended|late|answered|skipped|last} ──────────
-- «Өөр асуулт» (2026-12-08, Agapé шиг үнэгүй): хэн ч хариулаагүй асуултыг дараагийнхаар солино, хосод өдөрт НЭГ удаа.
-- Хайрт нь хариулчихсан бол солихгүй (хариулт нь алга болно). Алгассан асуулт түүхэнд орохгүй, дараалсан өдөрт нөлөөгүй.
create or replace function public.tf_skip(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; c record; v_pos int; n_q int;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  select * into c from tf_couples where id = m.couple_id for update;
  if c.ended_at is not null then return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  perform tf_advance(c.id);
  select * into c from tf_couples where id = m.couple_id;
  v_pos := case when (p->>'pos') ~ '^[0-9]{1,5}$' then (p->>'pos')::int else -1 end;
  if v_pos <> c.cur then return jsonb_build_object('ok', false, 'why', 'late'); end if;
  if exists (select 1 from tf_answers where couple_id = c.id and pos = c.cur) then
    return jsonb_build_object('ok', false, 'why', 'answered');
  end if;
  if c.skip_day = tf_today() then return jsonb_build_object('ok', false, 'why', 'skipped'); end if;
  n_q := tf_next_pos(c.id);
  if n_q is null then return jsonb_build_object('ok', false, 'why', 'last'); end if;
  update tf_couples set cur = n_q, cur_day = tf_today(), done_day = null, skip_day = tf_today() where id = c.id;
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
    if extract(hour from now() at time zone m.tz) >= (select notify_hour from tf_members where id = m.id) then
      update tf_members set daily_sent = (now() at time zone m.tz)::date where id = m.id;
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
  if not exists (select 1 from tf_push where member_id = v_partner)
     or exists (select 1 from tf_members where id = v_partner and 'nudge' = any(notify_off)) then
    return jsonb_build_object('ok', false, 'why', 'nopush');
  end if;
  update tf_members set nudged_at = now() where id = m.id;
  perform tf_note(v_partner, m.name || ' өнөөдрийн асуултыг санууллаа.', 'nudge', 'today');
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
  perform tf_note(v_partner, m.name || ' хосоо дуусгалаа. Хүсвэл шинэ хос эхлүүлж болно.', 'end', 'today');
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
  insert into tf_members (couple_id, name, token_hash, device, src, notify_hour, email_hash, email_hint, email, notify_off, avatar, avatar_v)
    values (v_cid, m.name, tf_hash(tf_new_token()), m.device, m.src, m.notify_hour, m.email_hash, m.email_hint, m.email, m.notify_off,
            m.avatar, m.avatar_v)
    returning id into v_new;
  update tf_members set moved_to = v_new, email_hash = null, email_hint = null, email = null where id = m.id;
  update tf_push set member_id = v_new where member_id = m.id;
  if v_join then
    perform tf_note((select id from tf_members where couple_id = v_cid and id <> v_new order by id limit 1),
                            m.name || ' чамтай нэгдлээ. Өнөөдрийн асуулт хүлээж байна.', 'join', 'today');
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
declare p jsonb; v_mid bigint; v_ids bigint[]; v_cids bigint[]; v_c bigint; v_name text; v_left bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  v_mid := tf_auth(p->>'token');
  if v_mid is null then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  select name into v_name from tf_members where id = v_mid;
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
  delete from tf_reacts where member_id = any(v_ids);
  delete from tf_comments where member_id = any(v_ids);
  delete from tf_pack_a where member_id = any(v_ids);
  delete from tf_quiz_a where member_id = any(v_ids);
  delete from tf_test_a where member_id = any(v_ids);
  delete from tf_dates where member_id = any(v_ids);
  delete from tf_memories where member_id = any(v_ids);
  delete from tf_moods where member_id = any(v_ids);
  delete from tf_notes where member_id = any(v_ids);
  delete from tf_who_a where member_id = any(v_ids);
  delete from tf_week_done where member_id = any(v_ids);
  update tf_answers set media_id = null where member_id = any(v_ids);
  delete from tf_media where member_id = any(v_ids);
  delete from tf_members where id = any(v_ids);
  foreach v_c in array v_cids loop
    if exists (select 1 from tf_members where couple_id = v_c) then
      -- Үлдсэн хүний хос ДУУСНА (2026-12-08 засвар): эс бөгөөс хуучин урилгаар шинэ хүн нэгдэж хуучин хосын хариулт,
      -- болзоо, ой, тестийг өвлөнө. Үлдсэн хүн «Шинэ хос эхлүүлэх»-ээр шинэ урилга авна (tf_restart).
      update tf_couples set ended_at = now(), ended_by = v_mid, done_day = null where id = v_c and ended_at is null
        returning (select id from tf_members where couple_id = v_c order by id limit 1) into v_left;
      if v_left is not null then
        perform tf_note(v_left, coalesce(nullif(v_name, ''), 'Хайрт чинь') || ' бүртгэлээ устгасан. Хүсвэл шинэ хос эхлүүлж болно.', 'end', 'today');
        v_left := null;
      end if;
    else
      delete from tf_answers where couple_id = v_c;
      delete from tf_reacts where couple_id = v_c;
      delete from tf_comments where couple_id = v_c;
      delete from tf_pack_a where couple_id = v_c;
      delete from tf_quiz_a where couple_id = v_c;
      delete from tf_test_a where couple_id = v_c;
      delete from tf_dates where couple_id = v_c;
      delete from tf_dates_done where couple_id = v_c;
      delete from tf_who_a where couple_id = v_c;
      delete from tf_week_done where couple_id = v_c;
      delete from tf_week where couple_id = v_c;
      delete from tf_couples where id = v_c;
    end if;
  end loop;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_info  {}  →  {ok, mail}: нүүр хуудас имэйлээр нэвтрэх хэсгийг харуулах эсэх ──────
-- q0 = шинэ хосын эхний асуулт: нэвтрээгүй хүн бүртгүүлэхээсээ өмнө хариулна (2026-12-09).
create or replace function public.tf_info(payload json)
returns jsonb language sql security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('ok', true, 'mail', tf_mail_on(),
    'google', coalesce((select value from tf_config where key = 'google_client'), ''),
    'q0', replace(tf_qtext(0, payload::jsonb->>'lang'), '{n}', tf_nobody(payload::jsonb->>'lang'))) $$;

-- ── POST /rpc/tf_visit  {device, kind, src}  →  {ok} ── нэвтрээгүй хүний алхам (удирдлагын шилжилтийн самбарт).
-- Хөтөчийн автомат тест (HeadlessChrome), ботыг тоолохгүй. Нэг IP-ээс цагт 120.
create or replace function public.tf_visit(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_dev text; v_kind text; v_hash text; v_ua text;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  v_dev := tf_dev(p->>'device'); v_kind := coalesce(p->>'kind', '');
  if v_dev = '' or v_kind not in ('home', 'try', 'join', 'joinans', 'share') then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  begin v_ua := coalesce(nullif(current_setting('request.headers', true), '')::jsonb->>'user-agent', '');
  exception when others then v_ua := ''; end;
  if v_ua ~* '(headless|bot|crawl|spider|preview|lighthouse)' then return jsonb_build_object('ok', true); end if;
  v_hash := tf_ip_hash();
  if v_hash <> '' and (select count(*) from tf_hits where ip_hash = v_hash and kind = 'visit' and at > now() - interval '1 hour') >= 120 then
    return jsonb_build_object('ok', false, 'why', 'limit');
  end if;
  insert into tf_hits (ip_hash, kind) values (v_hash, 'visit');
  insert into tf_visits (device, kind, src) values (v_dev, v_kind, tf_src(p->>'src')) on conflict (device, kind) do nothing;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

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
  if not tf_mail_room(v_mid is null) then return jsonb_build_object('ok', false, 'why', 'busy'); end if;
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

-- ═════════ Тоглох, хамтдаа (2026-12-08) ═════════
-- Бүгд: хос дууссан бол 'ended'. Хариултын, сэтгэгдлийн бичвэр мэдэгдэлд ХЭЗЭЭ Ч орохгүй (зөвхөн нэр).

-- ── POST /rpc/tf_react  {token, k, e}  →  {ok} | why: auth · ended · closed · bad ──
-- e = '❤️','😂','🥹','😮','🔥' эсвэл '' (арилгах). Нэг хүн нэг асуултад нэг сэтгэл хөдлөл (солигдоно).
create or replace function public.tf_react(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v_k text; v_e text; v_old text; v_partner bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then
    return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  v_k := coalesce(p->>'k', '');
  if not tf_k_open(m.couple_id, v_k) then return jsonb_build_object('ok', false, 'why', 'closed'); end if;
  v_e := coalesce(p->>'e', '');
  if v_e <> '' and v_e not in ('❤️', '😂', '🥹', '😮', '🔥') then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  select emoji into v_old from tf_reacts where member_id = m.id and k = v_k;
  if v_e = '' then
    delete from tf_reacts where member_id = m.id and k = v_k;
    return jsonb_build_object('ok', true);
  end if;
  insert into tf_reacts (member_id, couple_id, k, emoji) values (m.id, m.couple_id, v_k, v_e)
    on conflict (member_id, k) do update set emoji = excluded.emoji, created_at = now();
  v_partner := tf_partner(m.id);
  if v_old is distinct from v_e and v_partner is not null and (m.ping_at is null or m.ping_at < now() - interval '2 minutes') then
    update tf_members set ping_at = now() where id = m.id;
    perform tf_note(v_partner, m.name || ' чиний хариултад ' || v_e || ' дарлаа.', 'social', 'k:' || v_k);
  end if;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_comment  {token, k, b}  →  {ok} | why: auth · ended · closed · len · limit ──
-- Нээгдсэн асуултын доор хоёулаа ярилцана. Хүн өдөрт 60 хүртэл. Хайртад мэдэгдэл (бичвэргүй), 2 минутад нэг.
create or replace function public.tf_comment(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v_k text; v_b text; v_partner bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then
    return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  v_k := coalesce(p->>'k', '');
  if not tf_k_open(m.couple_id, v_k) then return jsonb_build_object('ok', false, 'why', 'closed'); end if;
  v_b := btrim(coalesce(p->>'b', ''));
  if char_length(v_b) < 1 or char_length(v_b) > 300 then return jsonb_build_object('ok', false, 'why', 'len'); end if;
  if (select count(*) from tf_comments where member_id = m.id and created_at > now() - interval '24 hours') >= 60 then
    return jsonb_build_object('ok', false, 'why', 'limit');
  end if;
  insert into tf_comments (couple_id, member_id, k, body) values (m.couple_id, m.id, v_k, v_b);
  v_partner := tf_partner(m.id);
  if v_partner is not null and (m.ping_at is null or m.ping_at < now() - interval '2 minutes') then
    update tf_members set ping_at = now() where id = m.id;
    perform tf_note(v_partner, m.name || ' хариултын доор сэтгэгдэл бичлээ.', 'social', 'k:' || v_k);
  end if;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_more  {token}  →  «Тоглох», «Хамтдаа»-гийн бүх зүйл ──
-- quiz: дараагийн асуулт, өнөөдөр үлдсэн тоо, оноо, сүүлийн 30 үр дүн. packs: багц бүрийн тоо.
-- test: хайрын хэлний тест (хайртынх ЗӨВХӨН өөрөө бөглөсний дараа). dates: миний сонгосон, тохирсон, хийсэн (хайртынх нууц).
create or replace function public.tf_more(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v_partner bigint; v_next jsonb; v_res jsonb; v_packs jsonb; ql record; wl record;
  v_sc_me int; v_sc_them int; v_sc_n int; v_tm jsonb; v_tt jsonb; v_tm_at timestamptz; v_tm_prev jsonb; v_tm_prev_at timestamptz;
  v_who jsonb; v_week jsonb; v_wn int;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then
    return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  v_partner := tf_partner(m.id);

  -- «Хэр сайн мэдэх вэ?»: хайрт чинь хариулчихсан асуулт эхэнд (тэгвэл шууд үр дүн гарна).
  select jsonb_build_object('n', q.n, 'q', q.q, 'o', q.opts) into v_next
    from tf_quiz_q q
   where tf_sees(m.couple_id, q.live) and not exists (select 1 from tf_quiz_a a where a.member_id = m.id and a.n = q.n)
   order by exists (select 1 from tf_quiz_a b where b.member_id = v_partner and b.n = q.n) desc, q.n
   limit 1;
  select * into ql from tf_play_left('quiz', m.id, v_partner, 5);
  select * into wl from tf_play_left('who', m.id, v_partner, 10);
  select count(*) filter (where a.guess = b.self), count(*) filter (where b.guess = a.self), count(*)
    into v_sc_me, v_sc_them, v_sc_n
    from tf_quiz_a a join tf_quiz_a b on b.n = a.n and b.member_id = v_partner
   where a.member_id = m.id;
  select coalesce(jsonb_agg(x.r order by x.at desc), '[]'::jsonb) into v_res from (
    select jsonb_build_object('n', q.n, 'q', q.q, 'o', q.opts, 'ms', a.self, 'mg', a.guess, 'ts', b.self, 'tg', b.guess) as r,
           greatest(a.created_at, b.created_at) as at
      from tf_quiz_a a
      join tf_quiz_a b on b.n = a.n and b.member_id = v_partner
      join tf_quiz_q q on q.n = a.n
     where a.member_id = m.id
     order by at desc limit 30) x;

  select coalesce(jsonb_agg(jsonb_build_object(
      'id', k.id, 't', k.title, 'd', k.descr, 'e', k.emoji, 's', k.season,
      'n', (select count(*) from tf_pack_q where pack = k.id),
      'mine', (select count(*) from tf_pack_a where member_id = m.id and pack = k.id),
      'both', (select count(*) from tf_pack_a a join tf_pack_a b on b.pack = a.pack and b.n = a.n and b.member_id = v_partner
                where a.member_id = m.id and a.pack = k.id),
      'wait', (select count(*) from tf_pack_a b where b.member_id = v_partner and b.pack = k.id
                and not exists (select 1 from tf_pack_a a where a.member_id = m.id and a.pack = b.pack and a.n = b.n))
    ) order by k.sort, k.id), '[]'::jsonb) into v_packs from tf_packs k where tf_sees(m.couple_id, k.live);

  -- «Хэн нь илүү?» (2026-12-10): хоёулаа сонгосон бол нээгдэнэ. pick 0 = өөрөө, 1 = хайрт → тохирсон = a.pick <> b.pick.
  select jsonb_build_object(
      'next', (select jsonb_build_object('n', q.n, 'q', q.q) from tf_who_q q
                where tf_sees(m.couple_id, q.live) and not exists (select 1 from tf_who_a a where a.member_id = m.id and a.n = q.n)
                order by exists (select 1 from tf_who_a b where b.member_id = v_partner and b.n = q.n) desc, q.n limit 1),
      'left', wl.left_n, 'day', wl.mine_n + wl.left_n,
      'total', (select count(*) from tf_who_q q where tf_sees(m.couple_id, q.live)),
      'mine', (select count(*) from tf_who_a where member_id = m.id),
      'n', (select count(*) from tf_who_a a join tf_who_a b on b.n = a.n and b.member_id = v_partner where a.member_id = m.id),
      'agree', (select count(*) from tf_who_a a join tf_who_a b on b.n = a.n and b.member_id = v_partner
                 where a.member_id = m.id and a.pick <> b.pick),
      'wait', (select count(*) from tf_who_a b where b.member_id = v_partner
                and not exists (select 1 from tf_who_a a where a.member_id = m.id and a.n = b.n)),
      'res', (select coalesce(jsonb_agg(x.r order by x.at desc), '[]'::jsonb) from (
                select jsonb_build_object('n', q.n, 'q', q.q, 'mp', a.pick, 'tp', b.pick) as r, greatest(a.created_at, b.created_at) as at
                  from tf_who_a a join tf_who_a b on b.n = a.n and b.member_id = v_partner join tf_who_q q on q.n = a.n
                 where a.member_id = m.id order by at desc limit 30) x)
    ) into v_who;

  -- 7 хоногийн даалгавар (2026-12-10): хоёулаа «Хийлээ» дарвал биелсэнд тооцно.
  v_wn := tf_week_pick(m.couple_id);
  select jsonb_build_object(
      'cur', (select jsonb_build_object('n', q.n, 'e', q.e, 't', q.t, 'b', q.b,
                'me', exists (select 1 from tf_week_done d where d.couple_id = m.couple_id and d.n = q.n and d.member_id = m.id),
                'them', exists (select 1 from tf_week_done d where d.couple_id = m.couple_id and d.n = q.n and d.member_id = v_partner))
                from tf_week_ch q where q.n = v_wn),
      'end', to_char(date_trunc('week', tf_today())::date + 6, 'YYYY-MM-DD'),
      'swap', (select count(*) from tf_week w where w.couple_id = m.couple_id and w.wk = date_trunc('week', tf_today())::date) < 2
              and not exists (select 1 from tf_week_done d where d.couple_id = m.couple_id and d.n = v_wn),
      'both', (select count(*) from (select n from tf_week_done where couple_id = m.couple_id group by n having count(*) = 2) x),
      'total', (select count(*) from tf_week_ch q where tf_sees(m.couple_id, q.live))
    ) into v_week;

  select ans, created_at, prev, prev_at into v_tm, v_tm_at, v_tm_prev, v_tm_prev_at from tf_test_a where member_id = m.id and test = 'love';
  select ans into v_tt from tf_test_a where member_id = v_partner and test = 'love';

  return jsonb_build_object('ok', true,
    'partner', (select name from tf_members where id = v_partner),
    'quiz', jsonb_build_object('next', v_next, 'left', ql.left_n, 'day', ql.mine_n + ql.left_n,
      'me', v_sc_me, 'them', v_sc_them, 'n', v_sc_n, 'res', v_res,
      'total', (select count(*) from tf_quiz_q q where tf_sees(m.couple_id, q.live)),
      'wait', (select count(*) from tf_quiz_a b where b.member_id = v_partner
                and not exists (select 1 from tf_quiz_a a where a.member_id = m.id and a.n = b.n))),
    'packs', v_packs,
    'who', v_who,
    'week', v_week,
    'test', jsonb_build_object('mine', v_tm, 'theirs', case when v_tm is not null then v_tt end, 'theirs_done', v_tt is not null,
      'mine_at', v_tm_at, 'prev', v_tm_prev, 'prev_at', v_tm_prev_at),
    'dates', jsonb_build_object(
      'mine', coalesce((select jsonb_agg(idea order by idea) from tf_dates where member_id = m.id), '[]'::jsonb),
      'match', coalesce((select jsonb_agg(a.idea order by a.idea) from tf_dates a join tf_dates b on b.idea = a.idea and b.member_id = v_partner
                          where a.member_id = m.id), '[]'::jsonb),
      'done', coalesce((select jsonb_agg(idea order by at desc) from tf_dates_done where couple_id = m.couple_id), '[]'::jsonb),
      'theirs', (select count(*) from tf_dates where member_id = v_partner))
  );
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_pack  {token, pack}  →  {ok, pack:{…}, qs:[{n, q, mine, theirs_done, theirs, x}]} | why: auth · ended · gone ──
create or replace function public.tf_pack(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; k record; v_partner bigint; v_qs jsonb;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then
    return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  select * into k from tf_packs where id = coalesce(p->>'pack', '');
  if not found or not tf_sees(m.couple_id, k.live) then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
  v_partner := tf_partner(m.id);
  select coalesce(jsonb_agg(jsonb_build_object('n', q.n, 'q', q.q, 'mine', a.a, 'theirs_done', b.a is not null,
      'theirs', case when a.a is not null then b.a end,
      'x', case when a.a is not null and b.a is not null then tf_k_extra(m.couple_id, m.id, 'p' || k.id || '.' || q.n) end
    ) order by q.n), '[]'::jsonb) into v_qs
    from tf_pack_q q
    left join tf_pack_a a on a.member_id = m.id and a.pack = q.pack and a.n = q.n
    left join tf_pack_a b on b.member_id = v_partner and b.pack = q.pack and b.n = q.n
   where q.pack = k.id;
  return jsonb_build_object('ok', true, 'pack', jsonb_build_object('id', k.id, 't', k.title, 'd', k.descr, 'e', k.emoji),
    'partner', (select name from tf_members where id = v_partner), 'qs', v_qs);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_pack_answer  {token, pack, n, a}  →  {ok} | why: auth · ended · gone · len · done ──
create or replace function public.tf_pack_answer(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; k record; v_n int; v_a text; v_partner bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  perform 1 from tf_couples where id = m.couple_id for update;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then
    return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  select * into k from tf_packs where id = coalesce(p->>'pack', '');
  if not found or not tf_sees(m.couple_id, k.live) then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
  v_n := case when coalesce(p->>'n', '') ~ '^[0-9]{1,4}$' then (p->>'n')::int else -1 end;
  if not exists (select 1 from tf_pack_q where pack = k.id and n = v_n) then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
  v_a := btrim(coalesce(p->>'a', ''));
  if char_length(v_a) < 1 or char_length(v_a) > 500 then return jsonb_build_object('ok', false, 'why', 'len'); end if;
  if exists (select 1 from tf_pack_a where member_id = m.id and pack = k.id and n = v_n) then
    return jsonb_build_object('ok', false, 'why', 'done'); end if;
  insert into tf_pack_a (member_id, couple_id, pack, n, a) values (m.id, m.couple_id, k.id, v_n, v_a);
  v_partner := tf_partner(m.id);
  if v_partner is not null then
    perform tf_play_note(v_partner, m.name || ' «' || k.title || '» багцын нэг асуултад хариуллаа. ' ||
      case when exists (select 1 from tf_pack_a where member_id = v_partner and pack = k.id and n = v_n)
           then 'Та хоёрын хариулт нээгдлээ.' else 'Чиний ээлж.' end, 'pack:' || k.id);
  end if;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_quiz_answer  {token, n, self, guess}  →  {ok} | why: auth · ended · gone · bad · done · day ──
-- self = өөрийн сонголт, guess = хайрт чинь юу сонгох бол. Хос өдөрт 5 шинэ асуулт (УБ, tf_play_left).
create or replace function public.tf_quiz_answer(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; q record; v_n int; v_s int; v_g int; v_len int; v_partner bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  perform 1 from tf_members where id = m.id for update;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then
    return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  v_n := case when coalesce(p->>'n', '') ~ '^[0-9]{1,4}$' then (p->>'n')::int else -1 end;
  select * into q from tf_quiz_q where n = v_n;
  if not found or not tf_sees(m.couple_id, q.live) then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
  v_len := jsonb_array_length(q.opts);
  v_s := case when coalesce(p->>'self', '') ~ '^[0-9]$' then (p->>'self')::int else -1 end;
  v_g := case when coalesce(p->>'guess', '') ~ '^[0-9]$' then (p->>'guess')::int else -1 end;
  if v_s < 0 or v_s >= v_len or v_g < 0 or v_g >= v_len then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  if exists (select 1 from tf_quiz_a where member_id = m.id and n = v_n) then return jsonb_build_object('ok', false, 'why', 'done'); end if;
  v_partner := tf_partner(m.id);
  if not exists (select 1 from tf_quiz_a where member_id = v_partner and n = v_n)
     and (select open_n from tf_play_left('quiz', m.id, v_partner, 5)) <= 0 then
    return jsonb_build_object('ok', false, 'why', 'day');
  end if;
  insert into tf_quiz_a (member_id, couple_id, n, self, guess) values (m.id, m.couple_id, v_n, v_s, v_g);
  if v_partner is not null then
    perform tf_play_note(v_partner, m.name || ' «Хэр сайн мэдэх вэ?» тоглолоо. ' ||
      case when exists (select 1 from tf_quiz_a where member_id = v_partner and n = v_n)
           then 'Тааврын дүн гарлаа.' else 'Чиний ээлж.' end, 'quiz');
  end if;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_who_answer  {token, n, pick}  →  {ok} | why: auth · ended · gone · bad · done · day ──
-- «Хэн нь илүү?» (2026-12-10): pick 0 = би, 1 = хайрт минь. Хос өдөрт 10 шинэ асуулт (УБ, tf_play_left).
create or replace function public.tf_who_answer(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; q record; v_n int; v_pick int; v_partner bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  perform 1 from tf_members where id = m.id for update;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then
    return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  v_n := case when coalesce(p->>'n', '') ~ '^[0-9]{1,4}$' then (p->>'n')::int else -1 end;
  select * into q from tf_who_q where n = v_n;
  if not found or not tf_sees(m.couple_id, q.live) then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
  v_pick := case when coalesce(p->>'pick', '') in ('0', '1') then (p->>'pick')::int else -1 end;
  if v_pick < 0 then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  if exists (select 1 from tf_who_a where member_id = m.id and n = v_n) then return jsonb_build_object('ok', false, 'why', 'done'); end if;
  v_partner := tf_partner(m.id);
  if not exists (select 1 from tf_who_a where member_id = v_partner and n = v_n)
     and (select open_n from tf_play_left('who', m.id, v_partner, 10)) <= 0 then
    return jsonb_build_object('ok', false, 'why', 'day');
  end if;
  insert into tf_who_a (member_id, couple_id, n, pick) values (m.id, m.couple_id, v_n, v_pick);
  if v_partner is not null then
    perform tf_play_note(v_partner, m.name || ' «Хэн нь илүү?» тоглолоо. ' ||
      case when exists (select 1 from tf_who_a where member_id = v_partner and n = v_n)
           then 'Та хоёрын сонголт нээгдлээ.' else 'Чиний ээлж.' end, 'who');
  end if;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_week_set  {token, n, act: done · undo · swap}  →  {ok} | why: auth · ended · gone · stale · bad · done · swap ──
-- n = апп-ын харуулж буй даалгавар (өөр болчихсон бол stale). swap = долоо хоногт нэг, хэн ч хийгээгүй үед.
create or replace function public.tf_week_set(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v_n int; v_act text; v_wk date := date_trunc('week', tf_today())::date; v_partner bigint; v_t text;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  perform 1 from tf_couples where id = m.couple_id for update;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then
    return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  v_n := tf_week_pick(m.couple_id);
  if v_n is null then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
  if coalesce(p->>'n', '') <> v_n::text then return jsonb_build_object('ok', false, 'why', 'stale'); end if;
  v_act := coalesce(p->>'act', '');
  v_partner := tf_partner(m.id);
  if v_act = 'done' then
    insert into tf_week_done (couple_id, n, member_id) values (m.couple_id, v_n, m.id) on conflict do nothing;
    if found and v_partner is not null then
      select t into v_t from tf_week_ch where n = v_n;
      perform tf_note(v_partner, m.name || ' «' || v_t || '» даалгаврыг хийлээ гэж тэмдэглэлээ. ' ||
        case when exists (select 1 from tf_week_done where couple_id = m.couple_id and n = v_n and member_id = v_partner)
             then 'Та хоёр энэ долоо хоногийн даалгаврыг биелүүллээ.' else 'Чи ч хийгээд тэмдэглээрэй.' end, 'play', 'week');
    end if;
  elsif v_act = 'undo' then
    delete from tf_week_done where couple_id = m.couple_id and n = v_n and member_id = m.id;
  elsif v_act = 'swap' then
    if exists (select 1 from tf_week_done where couple_id = m.couple_id and n = v_n) then
      return jsonb_build_object('ok', false, 'why', 'done'); end if;
    if (select count(*) from tf_week where couple_id = m.couple_id and wk = v_wk) >= 2 then
      return jsonb_build_object('ok', false, 'why', 'swap'); end if;
    update tf_week set skipped = true where couple_id = m.couple_id and n = v_n;
    perform tf_week_pick(m.couple_id);
  else
    return jsonb_build_object('ok', false, 'why', 'bad');
  end if;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_tips  {token}  →  {ok, tips:[{n, topic, t, b}], today, total} | why: auth ──
-- Өдөр бүр НЭГ зөвлөмж нээгдэнэ (2026-12-10, CEO «бүгдийг харуулах нь дэмий, өдөр бүр апп руу татах хүчин зүйл»):
-- хосын эхний өдөр (tf_couples.created_at, УБ-ын огноо) 1-р зөвлөмж, дараагийн өдөр 2-р гэх мэт. ⛔ Маргаашийнх ХЭЗЭЭ Ч явахгүй
-- (апп дотроос ч харагдах ёсгүй). tips = өнөөдрийг хүртэл нээгдсэн (n-ээр), today = өнөөдрийн n, total = нийт тоо.
-- Бүгд нээгдсэний дараа өнөөдрийнх эхнээс нь эргэнэ (жагсаалт бүтэн).
create or replace function public.tf_tips(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; d int; tot int; td int;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  select greatest(0, (now() at time zone 'Asia/Ulaanbaatar')::date - (c.created_at at time zone 'Asia/Ulaanbaatar')::date)
    into d from tf_couples c where c.id = m.couple_id;
  d := coalesce(d, 0);
  select count(*) into tot from tf_tips where tf_sees(m.couple_id, live);
  if tot = 0 then return jsonb_build_object('ok', true, 'tips', '[]'::jsonb, 'today', null, 'total', 0); end if;
  with v as (select n, topic, t, b, row_number() over (order by n) - 1 as i from tf_tips where tf_sees(m.couple_id, live))
  select (select n from v where i = d % tot) into td;
  return jsonb_build_object('ok', true, 'today', td, 'total', tot, 'tips', (
    with v as (select n, topic, t, b, topic_en, t_en, b_en, row_number() over (order by n) - 1 as i from tf_tips where tf_sees(m.couple_id, live))
    select coalesce(jsonb_agg(case when m.lang = 'en' and t_en is not null and b_en is not null
        then jsonb_build_object('n', n, 'topic', coalesce(topic_en, topic), 't', t_en, 'b', b_en)
        else jsonb_build_object('n', n, 'topic', topic, 't', t, 'b', b) end order by n), '[]'::jsonb) from v where i <= d));
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_avatar_put  {token, img}  →  {ok, v} | why: auth · bad ──
-- img = 'data:image/jpeg;base64,…' (апп 160px болгож шахна, ≤ 15000 тэмдэгт; Caddy-гийн 16 KB хязгаарт багтана), '' = устгах.
create or replace function public.tf_avatar_put(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v_img text; v_v int;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  v_img := coalesce(p->>'img', '');
  if v_img <> '' and (char_length(v_img) > 15000 or v_img !~ '^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$') then
    return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  update tf_members set avatar = nullif(v_img, ''), avatar_v = avatar_v + 1 where id = m.id returning avatar_v into v_v;
  return jsonb_build_object('ok', true, 'v', case when v_img = '' then 0 else v_v end);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_avatar_get  {token, who: me · them}  →  {ok, img, v} | why: auth ──
create or replace function public.tf_avatar_get(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_mid bigint; o record;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  v_mid := tf_auth(p->>'token');
  if v_mid is null then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  select avatar, avatar_v into o from tf_members
   where id = case when p->>'who' = 'them' then tf_partner(v_mid) else v_mid end;
  return jsonb_build_object('ok', true, 'img', o.avatar, 'v', case when o.avatar is not null then o.avatar_v else 0 end);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_test_save  {token, test, ans}  →  {ok} | why: auth · ended · bad ──
-- Хайрын хэлний тест: ans = 30 сонголт (0 эсвэл 1; хуучин апп 15). Дахин бөглөж болно: сүүлийнх нь хадгалагдаж, өмнөх нь prev-д.
create or replace function public.tf_test_save(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v_ans jsonb; v_first boolean; v_partner bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then
    return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  if coalesce(p->>'test', '') <> 'love' then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  v_ans := p->'ans';
  if v_ans is null or jsonb_typeof(v_ans) <> 'array' or jsonb_array_length(v_ans) not in (15, 30)
     or exists (select 1 from jsonb_array_elements(v_ans) e where e::text not in ('0', '1')) then
    return jsonb_build_object('ok', false, 'why', 'bad');
  end if;
  v_first := not exists (select 1 from tf_test_a where member_id = m.id and test = 'love');
  insert into tf_test_a (member_id, couple_id, test, ans) values (m.id, m.couple_id, 'love', v_ans)
    on conflict (member_id, test) do update set prev = tf_test_a.ans, prev_at = tf_test_a.created_at, ans = excluded.ans, created_at = now(), fit = null;
  v_partner := tf_partner(m.id);
  if v_first and v_partner is not null then
    perform tf_note(v_partner, m.name || ' хайрын хэлний тест бөглөлөө. ' ||
      case when exists (select 1 from tf_test_a where member_id = v_partner and test = 'love')
           then 'Та хоёрын тестийн дүн гарлаа.' else 'Хүсвэл чи ч тестээ бөглөж болно.' end, 'play', 'test');
  end if;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_love  {token}  →  {ok, mine, fit, guess, theirs, their_guess} | why: auth ──
-- Хайрын хэлний нэмэлт (2026-12-09): дүн таарсан эсэх, хайртын хэлийг таах, Өнөөдөр табын санаа (апп хайртын хариултаас бодно).
-- ⛔ theirs, their_guess ЗӨВХӨН өөрөө бөглөсний дараа (tf_more-ийн дүрэмтэй ижил). tf_more, tf_state-д хүрэхгүйн тулд тусдаа функц.
create or replace function public.tf_love(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v_partner bigint; v_ans jsonb; v_fit smallint; v_guess smallint; v_tans jsonb; v_tguess smallint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  select ans, fit, guess into v_ans, v_fit, v_guess from tf_test_a where member_id = m.id and test = 'love';
  if v_ans is null then return jsonb_build_object('ok', true, 'mine', false); end if;
  v_partner := tf_partner(m.id);
  if v_partner is not null then
    select ans, guess into v_tans, v_tguess from tf_test_a where member_id = v_partner and test = 'love';
  end if;
  return jsonb_build_object('ok', true, 'mine', true, 'fit', v_fit, 'guess', v_guess, 'theirs', v_tans, 'their_guess', v_tguess);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_test_fit  {token, fit}  fit: 1 тийм · 2 хэсэгчлэн · 3 үгүй  →  {ok} | why: auth · bad · none ──
create or replace function public.tf_test_fit(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v smallint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  v := case when coalesce(p->>'fit', '') ~ '^[123]$' then (p->>'fit')::smallint end;
  if v is null then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  update tf_test_a set fit = v where member_id = m.id and test = 'love';
  if not found then return jsonb_build_object('ok', false, 'why', 'none'); end if;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_test_guess  {token, guess}  guess: хайртын хамгийн хүчтэй хэл 0-4  →  {ok} | why: auth · ended · bad · none ──
-- Өөрөө бөглөсний дараа л. Анх таахад хайртад нь хонхны мэдэгдэл (tf_note), солиход дахин очихгүй.
create or replace function public.tf_test_guess(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v smallint; v_old smallint; v_had boolean;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then
    return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  v := case when coalesce(p->>'guess', '') ~ '^[0-4]$' then (p->>'guess')::smallint end;
  if v is null then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  select true, guess into v_had, v_old from tf_test_a where member_id = m.id and test = 'love';
  if v_had is null then return jsonb_build_object('ok', false, 'why', 'none'); end if;
  update tf_test_a set guess = v where member_id = m.id and test = 'love';
  if v_old is null then
    perform tf_note(tf_partner(m.id), m.name || ' чиний хайрын хэлийг тааж үзлээ. «Хамтдаа» хэсэгт хараарай.', 'play', 'test');
  end if;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_date  {token, idea, want}  →  {ok, match} | why: auth · ended · bad ──
-- Болзооны санааг «хиймээр байна» гэж тэмдэглэх/болих. Хайрт нь ч тэмдэглэсэн бол тохирно (хоёуланд мэдэгдэл).
-- Тохироогүй анхны сонголтод хайртад нь мэдэгдэл (6 цагт нэг, санааны нэргүй).
create or replace function public.tf_date(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v_i int; v_partner bigint; v_new boolean; v_match boolean := false;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then
    return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  v_i := case when coalesce(p->>'idea', '') ~ '^[0-9]{1,3}$' then (p->>'idea')::int else 0 end;
  if v_i < 1 or v_i > 500 then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  if coalesce((p->>'want')::boolean, false) then
    insert into tf_dates (member_id, couple_id, idea) values (m.id, m.couple_id, v_i) on conflict do nothing
      returning true into v_new;
    v_partner := tf_partner(m.id);
    v_match := v_partner is not null and exists (select 1 from tf_dates where member_id = v_partner and idea = v_i);
    if v_new and v_match and not exists (select 1 from tf_dates_done where couple_id = m.couple_id and idea = v_i) then
      perform tf_note(v_partner, 'Та хоёр ижил болзооны санаа сонгожээ.', 'play', 'dates');
    elsif v_new and v_partner is not null and not v_match
          and not exists (select 1 from tf_dates where member_id = m.id and idea <> v_i and created_at > now() - interval '6 hours') then
      -- 2026-12-09 (CEO «нөгөө хүндээ харагдахгүй байна»): анхны сонголтод хайртад нь 6 цагт нэг мэдэгдэл. Аль санаа гэдэг нууц.
      perform tf_note(v_partner, m.name || ' болзооны санаа сонголоо. Хүсвэл чи ч таалагдсан санаагаа сонгож болно.', 'play', 'dates');
    end if;
  else
    delete from tf_dates where member_id = m.id and idea = v_i;
  end if;
  return jsonb_build_object('ok', true, 'match', v_match);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_date_done  {token, idea, done}  →  {ok} | why: auth · ended · bad ──
create or replace function public.tf_date_done(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v_i int;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then
    return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  v_i := case when coalesce(p->>'idea', '') ~ '^[0-9]{1,3}$' then (p->>'idea')::int else 0 end;
  if v_i < 1 or v_i > 500 then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  if coalesce((p->>'done')::boolean, false) then
    insert into tf_dates_done (couple_id, idea) values (m.couple_id, v_i) on conflict do nothing;
  else
    delete from tf_dates_done where couple_id = m.couple_id and idea = v_i;
  end if;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_anniv  {token, day}  →  {ok, anniv} | why: auth · ended · bad ──
-- Хамт байж эхэлсэн өдөр (YYYY-MM-DD, 1950-иас өнөөдөр хүртэл). '' = арилгах. Хосын аль нэг нь тавина.
create or replace function public.tf_anniv(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; m record; v_d text; v_day date;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  select * into m from tf_members where id = tf_auth(p->>'token');
  if not found then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if exists (select 1 from tf_couples where id = m.couple_id and ended_at is not null) then
    return jsonb_build_object('ok', false, 'why', 'ended'); end if;
  v_d := coalesce(p->>'day', '');
  if v_d = '' then
    update tf_couples set anniv = null where id = m.couple_id;
    return jsonb_build_object('ok', true, 'anniv', null);
  end if;
  if v_d !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  begin v_day := v_d::date; exception when others then return jsonb_build_object('ok', false, 'why', 'bad'); end;
  if v_day < date '1950-01-01' or v_day > tf_today() then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  update tf_couples set anniv = v_day where id = m.couple_id;
  return jsonb_build_object('ok', true, 'anniv', to_char(v_day, 'YYYY-MM-DD'));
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
  -- Хонх (2026-12-09): өдрийн асуулт ба урилгын сануулга утасны мэдэгдэлгүй хүний хонхонд ч бичигдэнэ (push = зөвхөн бүртгэлтэй, унтраагаагүй).
  for r in
    select m.id, m.couple_id, m.lang, (v_at at time zone m.tz)::date as lday,
           exists (select 1 from tf_push x where x.member_id = m.id) and not ('daily' = any(m.notify_off)) as push
      from tf_members m
     where m.notify_hour <= extract(hour from v_at at time zone m.tz)::int
       and m.daily_sent is distinct from (v_at at time zone m.tz)::date
       and (select count(*) from tf_members y where y.couple_id = m.couple_id) = 2
       and m.moved_to is null
       and not exists (select 1 from tf_couples e where e.id = m.couple_id and e.ended_at is not null)
     order by m.id
  loop
    perform tf_advance_on(r.couple_id, v_day);
    update tf_members set daily_sent = r.lday where id = r.id;
    select * into c from tf_couples where id = r.couple_id;
    continue when c.done_day is not null;
    continue when exists (select 1 from tf_answers a where a.member_id = r.id and a.pos = c.cur);
    v_q := tf_qtext(c.cur, r.lang);
    continue when v_q is null;
    -- {n} = хайртынх нь нэр (апп-тай ижил дүрэм).
    body := case when r.lang = 'en' then 'Today''s question: ' else 'Өнөөдрийн асуулт: ' end || replace(v_q, '{n}', coalesce((select y.name from tf_members y
              where y.couple_id = r.couple_id and y.id <> r.id order by y.id limit 1), tf_nobody(r.lang)));
    -- Өмнөх өдрийн асуултын мөр хуучирлаа (уншсанд тооцно), өнөөдрийнх шинээр.
    update tf_notes n set read_at = coalesce(n.read_at, now()), seen_at = coalesce(n.seen_at, now())
     where n.member_id = r.id and n.kind = 'daily' and n.read_at is null;
    insert into tf_notes (member_id, kind, body, go) values (r.id, 'daily', left(body, 200), 'today');
    continue when not r.push;
    member_id := r.id;
    return next;
  end loop;
  -- Урилгын сануулга (2026-12-09): хос үүсгээд 24 цаг (7 хоногоос дотор) хайрт нь нэгдээгүй бол НЭГ л удаа.
  for r in
    select m.id, m.couple_id, cp.invite_sent_at from tf_members m join tf_couples cp on cp.id = m.couple_id
     where cp.ended_at is null and cp.invite_reminded is null
       and cp.created_at < v_at - interval '24 hours' and cp.created_at > v_at - interval '7 days'
       and m.notify_hour <= extract(hour from v_at at time zone m.tz)::int and m.moved_to is null
       and (select count(*) from tf_members y where y.couple_id = cp.id) = 1
     order by m.id
  loop
    update tf_couples set invite_reminded = v_day where id = r.couple_id;
    body := case when r.invite_sent_at is null then 'Хамт эхлэх бол хайртаа урь.'
      else 'Хайрт чинь хараахан нэгдээгүй байна. Хүсвэл урилгаа дахин илгээ.' end;
    if (select lang from tf_members where id = r.id) = 'en' then body := tf_en_note(body); end if;
    insert into tf_notes (member_id, kind, body, go) values (r.id, 'invite', body, 'today');
    continue when not exists (select 1 from tf_push x where x.member_id = r.id);
    member_id := r.id;
    return next;
  end loop;
end $$;

-- ═════════ Google-ээр нэвтрэх (2026-12-08, CEO «Тийм, Google») ═════════
-- Урсгал: апп Google-ийн хуудас руу шилжинэ (response_type=id_token + nonce) → буцаж ирээд id_token-оо tf_social_start-д өгнө →
--   `push` ажилтан Google-ээс шалгана (tokeninfo: aud = tf_config.google_client, iss, exp, nonce, email_verified) →
--   апп tf_social_finish-ээр (id + нууц түлхүүр) токеноо авна. Postgres RSA гарын үсэг шалгаж чаддаггүй тул шалгалт ажилтанд.
-- Хүн таних: tf_identities (google, sub) → хүн (moved_to гинжийг дагана). Байхгүй бол ИЖИЛ баталгаажсан имэйлтэй хүнд холбоно,
--   эс бөгөөс шинэ хүн (Google-ийн нэр, урилгатай бол нэгдэнэ) + имэйл нь холбогдоно. Бүртгэл устгахад холбоос устана (cascade).
-- Facebook, Apple: компанийн баталгаажуулалт хүлээж байна (Meta, Apple). Нэмэх бол provider-т нэмж ажилтанд шалгалт бич.
-- ⛔ Google-ийн токен, имэйл, нэр tf_social-д ТҮР: ажилтан шалгамагц токен арилна, нэвтэрмэгц имэйл/нэр арилна, өдрөөс хуучин мөр устана.
-- tf_config.google_client хоосон = Google-ээр нэвтрэх унтраалттай (апп товч харуулахгүй, tf_social_start 'off').
insert into tf_config (key, value) values ('google_client', '') on conflict (key) do nothing;

create table if not exists tf_identities (
  provider    text not null,
  subject     text not null,
  member_id   bigint not null references tf_members(id) on delete cascade,
  created_at  timestamptz not null default now(),
  primary key (provider, subject)
);
create index if not exists tf_identities_member_idx on tf_identities (member_id);

create table if not exists tf_social (
  id          bigserial primary key,
  key_hash    text not null,
  provider    text not null,
  cred        text,                              -- Google-ийн id_token: ажилтан шалгамагц null
  nonce       text not null default '',
  status      text not null default 'new',       -- new · ok · bad · used
  subject     text,
  email       text,                              -- баталгаажсан имэйл л (Google email_verified)
  name        text,
  err         text,
  ip_hash     text not null default '',
  created_at  timestamptz not null default now(),
  checked_at  timestamptz
);
create index if not exists tf_social_new_idx on tf_social (id) where status = 'new';

-- ── POST /rpc/tf_social_start  {provider, cred, nonce}  →  {ok, id, key} | why: off · bad · limit ──
create or replace function public.tf_social_start(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_prov text; v_cred text; v_nonce text; v_ip text; v_key text; v_id bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  if p is null or jsonb_typeof(p) <> 'object' then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  v_prov := coalesce(p->>'provider', '');
  if v_prov <> 'google' then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  if coalesce((select value from tf_config where key = 'google_client'), '') = '' then
    return jsonb_build_object('ok', false, 'why', 'off');
  end if;
  v_cred := coalesce(p->>'cred', '');
  v_nonce := coalesce(p->>'nonce', '');
  if char_length(v_cred) > 4096 or v_cred !~ '^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$'
     or v_nonce !~ '^[A-Za-z0-9_-]{16,64}$' then
    return jsonb_build_object('ok', false, 'why', 'bad');
  end if;
  v_ip := tf_ip_hash();
  if v_ip <> '' and (select count(*) from tf_hits where ip_hash = v_ip and kind = 'social' and at > now() - interval '1 hour') >= 30 then
    return jsonb_build_object('ok', false, 'why', 'limit');
  end if;
  insert into tf_hits (ip_hash, kind) values (v_ip, 'social');
  delete from tf_social where created_at < now() - interval '1 day';
  v_key := tf_new_token();
  insert into tf_social (key_hash, provider, cred, nonce, ip_hash) values (tf_hash(v_key), v_prov, v_cred, v_nonce, v_ip)
    returning id into v_id;
  perform pg_notify('tf_wake', 'social');
  return jsonb_build_object('ok', true, 'id', v_id, 'key', v_key);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_social_finish  {id, key, invite?, device, src}  →  {ok, token, existing | created}
--      | why: wait (ажилтан шалгаж байна, дахин дууд) · bad (Google татгалзсан) · net (ажилтан хариулаагүй) · gone · full · limit ──
-- full/gone (урилга хүчингүй) үед мөр хэрэглэгдээгүй хэвээр: апп урилгагүйгээр дахин дуудаж өөрийн хосыг үүсгэнэ.
create or replace function public.tf_social_finish(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; r record; v_id bigint; v_mid bigint; v_nxt bigint; v_tok text; v_inv text; v_name text; res jsonb; i int := 0;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  if p is null or jsonb_typeof(p) <> 'object' then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  v_id := case when coalesce(p->>'id', '') ~ '^[0-9]{1,18}$' then (p->>'id')::bigint end;
  select * into r from tf_social where id = v_id and key_hash = tf_hash(coalesce(p->>'key', '')) for update;
  if not found or r.status = 'used' then return jsonb_build_object('ok', false, 'why', 'gone'); end if;
  if r.status = 'new' then
    if r.created_at < now() - interval '45 seconds' then
      update tf_social set status = 'bad', cred = null, err = coalesce(err, 'timeout') where id = r.id;
      return jsonb_build_object('ok', false, 'why', 'net');
    end if;
    return jsonb_build_object('ok', false, 'why', 'wait');
  end if;
  if r.status <> 'ok' then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  if r.checked_at < now() - interval '15 minutes' then
    update tf_social set status = 'used', subject = null, email = null, name = null where id = r.id;
    return jsonb_build_object('ok', false, 'why', 'gone');
  end if;

  -- 1. Энэ Google бүртгэл аль хэдийн холбогдсон (хосоо сольсон хүн шинэ мөртэй: moved_to гинж).
  select member_id into v_mid from tf_identities where provider = r.provider and subject = r.subject;
  while v_mid is not null and i < 50 loop
    select moved_to into v_nxt from tf_members where id = v_mid;
    exit when v_nxt is null;
    v_mid := v_nxt; i := i + 1;
  end loop;
  -- 2. Ижил баталгаажсан имэйлтэй хүн (имэйлээр бүртгүүлсэн): тэр хүнд холбоно.
  if v_mid is null and coalesce(r.email, '') <> '' then
    select id into v_mid from tf_members where email_hash = tf_email_hash(r.email) order by id desc limit 1;
    if v_mid is not null then
      insert into tf_identities (provider, subject, member_id) values (r.provider, r.subject, v_mid) on conflict do nothing;
    end if;
  end if;
  if v_mid is not null then
    v_tok := tf_new_token();
    insert into tf_tokens (member_id, token_hash) values (v_mid, tf_hash(v_tok));
    delete from tf_tokens where member_id = v_mid
       and id not in (select id from tf_tokens where member_id = v_mid order by id desc limit 8);
    update tf_members set last_seen = now() where id = v_mid;
    update tf_social set status = 'used', subject = null, email = null, name = null where id = r.id;
    return jsonb_build_object('ok', true, 'token', v_tok, 'existing', true);
  end if;

  -- 3. Шинэ хүн: Google-ийн нэр (дараа нь «Миний бүртгэл»-ээс солино), урилгатай бол нэгдэнэ.
  v_name := tf_clean_name(r.name);
  if v_name = '' then v_name := tf_clean_name(split_part(coalesce(r.email, ''), '@', 1)); end if;
  if v_name = '' then v_name := 'Нэргүй'; end if;
  v_inv := lower(btrim(coalesce(p->>'invite', '')));
  if v_inv <> '' then
    res := tf_join(jsonb_build_object('invite', v_inv, 'name', v_name, 'device', p->>'device', 'src', p->>'src')::json);
  else
    res := tf_create(jsonb_build_object('name', v_name, 'device', p->>'device', 'src', p->>'src')::json);
  end if;
  if not coalesce((res->>'ok')::boolean, false) or coalesce(res->>'token', '') = '' then
    return jsonb_build_object('ok', false, 'why', coalesce(res->>'why', 'err'));
  end if;
  v_mid := tf_auth(res->>'token');
  if coalesce(r.email, '') <> '' then
    update tf_members set email_hash = tf_email_hash(r.email), email_hint = tf_email_hint(r.email), email = r.email where id = v_mid;
  end if;
  insert into tf_identities (provider, subject, member_id) values (r.provider, r.subject, v_mid) on conflict do nothing;
  update tf_social set status = 'used', subject = null, email = null, name = null where id = r.id;
  return jsonb_build_object('ok', true, 'token', res->>'token', 'created', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_notes  {token}  →  {ok, items:[{id, kind, b, go, at, new}]} ── хонхны жагсаалт (2026-12-09).
-- Зөвхөн одоогийн хосын мөр (tf_auth нь moved_to-гоор хамгийн сүүлийн мөрийг өгнө), сүүлийн 50, 60 хоногоос хуучныг устгана.
create or replace function public.tf_notes(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_mid bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  v_mid := tf_auth(p->>'token');
  if v_mid is null then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  delete from tf_notes where member_id = v_mid and created_at < now() - interval '60 days';
  return jsonb_build_object('ok', true, 'items', coalesce((select jsonb_agg(jsonb_build_object(
      'id', n.id, 'kind', n.kind, 'b', n.body, 'go', n.go, 'at', n.created_at, 'new', n.read_at is null) order by n.id desc)
    from (select * from tf_notes where member_id = v_mid order by id desc limit 50) n), '[]'::jsonb));
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_notes_read  {token, id} | {token, all: true}  →  {ok} ── мөрийг уншсан (товшсон) эсвэл бүгдийг.
create or replace function public.tf_notes_read(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_mid bigint; v_id bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  v_mid := tf_auth(p->>'token');
  if v_mid is null then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  if coalesce(p->>'all', '') = 'true' then
    update tf_notes set read_at = now(), seen_at = coalesce(seen_at, now()) where member_id = v_mid and read_at is null;
    return jsonb_build_object('ok', true);
  end if;
  begin v_id := (p->>'id')::bigint; exception when others then v_id := null; end;
  if v_id is null then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  update tf_notes set read_at = coalesce(read_at, now()), seen_at = coalesce(seen_at, now()) where member_id = v_mid and id = v_id;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

-- ── POST /rpc/tf_notes_seen  {token, upto}  →  {ok} ── хонхыг нээхэд уншсанд тооцно (upto хүртэлх, дараа ирснийг биш).
create or replace function public.tf_notes_seen(payload json)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p jsonb; v_mid bigint; v_upto bigint;
begin
  begin p := payload::jsonb; exception when others then p := null; end;
  v_mid := tf_auth(p->>'token');
  if v_mid is null then return jsonb_build_object('ok', false, 'why', 'auth'); end if;
  begin v_upto := (p->>'upto')::bigint; exception when others then v_upto := null; end;
  if v_upto is null then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  update tf_notes set seen_at = now() where member_id = v_mid and seen_at is null and id <= v_upto;
  return jsonb_build_object('ok', true);
exception when others then
  return jsonb_build_object('ok', false, 'why', 'err');
end $$;

revoke all on function public.tf_today(), public.tf_ip_hash(), public.tf_hash(text), public.tf_new_token(),
  public.tf_clean_name(text), public.tf_advance(bigint), public.tf_advance_on(bigint, date),
  public.tf_push_enqueue(bigint, text), public.tf_push_enqueue(bigint, text, text), public.tf_push_daily(timestamptz),
  public.tf_next_pos(bigint), public.tf_repair_plan(bigint), public.tf_media_ref(bigint),
  public.tf_note(bigint, text, text, text, text), public.tf_play_note(bigint, text, text) from public, anon, authenticated;
revoke all on function public.tf_dev(text), public.tf_src(text) from public, anon, authenticated;
revoke all on function public.tf_auth(text), public.tf_mail_on(), public.tf_email_norm(text), public.tf_email_hash(text),
  public.tf_email_hint(text), public.tf_code_new(), public.tf_code_hash(bigint, text), public.tf_mail_room(boolean),
  public.tf_code_issue(text, bigint, text, text), public.tf_streak(bigint) from public, anon, authenticated;
revoke all on function public.tf_partner(bigint), public.tf_k_open(bigint, text), public.tf_k_extra(bigint, bigint, text),
  public.tf_hist_rows(bigint, bigint, bigint, int, int) from public, anon, authenticated;
revoke all on function public.tf_create(json), public.tf_join(json), public.tf_state(json), public.tf_answer(json),
  public.tf_push_save(json), public.tf_push_off(json), public.tf_info(json), public.tf_email_start(json),
  public.tf_email_verify(json), public.tf_email_login(json), public.tf_email_login_verify(json), public.tf_nudge(json),
  public.tf_end(json), public.tf_restart(json), public.tf_rename(json), public.tf_logout(json), public.tf_delete_account(json),
  public.tf_react(json), public.tf_comment(json), public.tf_more(json), public.tf_pack(json), public.tf_pack_answer(json),
  public.tf_quiz_answer(json), public.tf_test_save(json), public.tf_date(json), public.tf_date_done(json), public.tf_anniv(json),
  public.tf_social_start(json), public.tf_social_finish(json), public.tf_skip(json), public.tf_answer_edit(json), public.tf_notify_set(json),
  public.tf_repair(json), public.tf_depth(json), public.tf_media_put(json), public.tf_media_get(json),
  public.tf_memories(json), public.tf_memory_add(json), public.tf_memory_del(json), public.tf_invited(json), public.tf_profile(json),
  public.tf_mood(json), public.tf_meet(json), public.tf_visit(json), public.tf_notes(json), public.tf_notes_seen(json), public.tf_notes_read(json),
  public.tf_history(json),
  public.tf_love(json), public.tf_test_fit(json), public.tf_test_guess(json),
  public.tf_who_answer(json), public.tf_week_set(json), public.tf_tips(json), public.tf_avatar_put(json), public.tf_avatar_get(json) from public;
revoke all on function public.tf_sees(bigint, boolean), public.tf_week_pick(bigint), public.tf_play_left(text, bigint, bigint, int) from public, anon, authenticated;
grant execute on function public.tf_create(json), public.tf_join(json), public.tf_state(json), public.tf_answer(json),
  public.tf_push_save(json), public.tf_push_off(json), public.tf_info(json), public.tf_email_start(json),
  public.tf_email_verify(json), public.tf_email_login(json), public.tf_email_login_verify(json), public.tf_nudge(json),
  public.tf_end(json), public.tf_restart(json), public.tf_rename(json), public.tf_logout(json), public.tf_delete_account(json),
  public.tf_react(json), public.tf_comment(json), public.tf_more(json), public.tf_pack(json), public.tf_pack_answer(json),
  public.tf_quiz_answer(json), public.tf_test_save(json), public.tf_date(json), public.tf_date_done(json), public.tf_anniv(json),
  public.tf_social_start(json), public.tf_social_finish(json), public.tf_skip(json), public.tf_answer_edit(json), public.tf_notify_set(json),
  public.tf_repair(json), public.tf_depth(json), public.tf_media_put(json), public.tf_media_get(json),
  public.tf_memories(json), public.tf_memory_add(json), public.tf_memory_del(json), public.tf_invited(json), public.tf_profile(json),
  public.tf_mood(json), public.tf_meet(json), public.tf_visit(json), public.tf_notes(json), public.tf_notes_seen(json), public.tf_notes_read(json),
  public.tf_history(json),
  public.tf_love(json), public.tf_test_fit(json), public.tf_test_guess(json),
  public.tf_who_answer(json), public.tf_week_set(json), public.tf_tips(json), public.tf_avatar_put(json), public.tf_avatar_get(json) to anon;

revoke all on tf_couples, tf_members, tf_questions, tf_answers, tf_hits, tf_push, tf_push_queue,
  tf_config, tf_tokens, tf_email_codes, tf_reacts, tf_comments, tf_packs, tf_pack_q, tf_pack_a, tf_quiz_q, tf_quiz_a,
  tf_test_a, tf_dates, tf_dates_done, tf_identities, tf_social, tf_streak_fix, tf_media, tf_memories, tf_moods, tf_visits, tf_notes,
  tf_who_q, tf_who_a, tf_week_ch, tf_week, tf_week_done, tf_tips from public, anon, authenticated;
revoke all on sequence tf_couples_id_seq, tf_members_id_seq, tf_hits_id_seq, tf_push_id_seq, tf_push_queue_id_seq,
  tf_tokens_id_seq, tf_email_codes_id_seq, tf_comments_id_seq, tf_social_id_seq, tf_media_id_seq, tf_memories_id_seq,
  tf_notes_id_seq from public, anon, authenticated;


commit;

notify pgrst, 'reload schema';
