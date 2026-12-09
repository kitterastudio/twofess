-- Twofess: асуултыг удирдлагаас засах ба асуулт бүрийн статистик (2026-12-09, CEO «удирдлагаас засаж, статистик харах»).
-- twofess.sql, twofess_questions.sql, twofess_packs.sql, twofess_quiz.sql-ийн ДАРАА ажиллуулна. Идемпотент.
-- Удирдлагын функцууд kittera-site репогийн db/games_admin_twofess.sql-д (энэ хүснэгтүүдийг уншина, засна).
--  · edited_at: удирдлагаас зассан асуулт. Асуултын файлуудыг дахин ажиллуулахад зассан бичвэрийг ДАРАХГҮЙ (on conflict … where edited_at is null).
--  · tf_q_edits: засварын түүх (хуучин, шинэ бичвэр), устахгүй.
--  · tf_skips: «Өөр асуулт» дарж алгассан асуулт. tf_skip()-ийг хөндөхгүй: tf_couples.skip_day өөрчлөгдөхөд trigger өмнөх cur-ыг бичнэ.
begin;
alter table tf_questions add column if not exists edited_at timestamptz;
alter table tf_pack_q    add column if not exists edited_at timestamptz;
alter table tf_quiz_q    add column if not exists edited_at timestamptz;

create table if not exists tf_q_edits (
  id      bigserial primary key,
  kind    text not null check (kind in ('d', 'p', 'z')),   -- d өдрийн · p багц · z «Хэр сайн мэдэх вэ?»
  key     text not null,                                    -- d: pos · p: pack.n · z: n
  old_q   text not null,
  new_q   text not null,
  old_x   jsonb,                                            -- гүн (d) эсвэл сонголтууд (z)
  new_x   jsonb,
  at      timestamptz not null default now()
);
create index if not exists tf_q_edits_key_idx on tf_q_edits (kind, key, id);

create table if not exists tf_skips (
  couple_id  bigint not null references tf_couples(id) on delete cascade,
  pos        integer not null,
  at         timestamptz not null default now(),
  primary key (couple_id, pos)
);

create or replace function public.tf_skips_log() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.skip_day is distinct from old.skip_day and new.skip_day is not null and new.cur <> old.cur then
    insert into tf_skips (couple_id, pos) values (old.id, old.cur) on conflict do nothing;
  end if;
  return new;
end $$;
drop trigger if exists tf_skips_trg on tf_couples;
create trigger tf_skips_trg after update of skip_day on tf_couples for each row execute function tf_skips_log();

revoke all on table tf_q_edits, tf_skips from public, anon, authenticated;
revoke all on function public.tf_skips_log() from public;
commit;
