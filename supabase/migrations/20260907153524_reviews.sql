-- Ratings and takes.
--
-- One table, because a take is not a post: it is the note on a rating of one
-- player in one match. Keeping the body as a column on the review makes that
-- structural rather than a convention the client is trusted to honour.
--
-- The football identifiers are text and carry no foreign keys. The squad,
-- fixture and appearance data stays bundled in the app — 2.4 MB that works
-- offline — so the server holds opinions only and never needs to know what a
-- player is. player_id, match_id and club_id are denormalised here purely so
-- the feed can be filtered by club without the server learning the league.

create table public.reviews (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  appearance_id text not null,
  match_id text not null,
  player_id text not null,

  -- The player's club in that fixture, not the author's.
  club_id text not null,

  -- The author's supporter identity at the moment of writing. Snapshotted, so
  -- a later club change never rewrites what somebody said from the old stand.
  supporter_club_id text not null,

  genel_puan numeric(3, 1) not null,
  attributes jsonb not null default '{}'::jsonb,
  body text,
  like_count integer not null default 0,

  -- Set by moderation, never by the author. Hidden reviews leave the feed and
  -- drop out of every aggregate.
  hidden boolean not null default false,
  created_at timestamptz not null default now(),
  edited_at timestamptz,

  constraint reviews_one_per_appearance unique (user_id, appearance_id),
  constraint reviews_score_range check (genel_puan >= 1 and genel_puan <= 10),
  constraint reviews_score_half_step check (genel_puan * 2 = trunc(genel_puan * 2)),
  constraint reviews_body_length check (body is null or char_length(body) <= 280),
  constraint reviews_body_not_blank check (body is null or btrim(body) <> ''),
  constraint reviews_attributes_object check (jsonb_typeof(attributes) = 'object')
);

create index reviews_appearance_idx on public.reviews (appearance_id) where not hidden;
create index reviews_player_idx on public.reviews (player_id) where not hidden;
create index reviews_author_idx on public.reviews (user_id, created_at desc);

-- The feed reads takes, not ratings: a score with no note never appears.
create index reviews_takes_idx
  on public.reviews (created_at desc)
  where body is not null and not hidden;

create index reviews_takes_club_idx
  on public.reviews (club_id, created_at desc)
  where body is not null and not hidden;

comment on column public.reviews.body is
  'The take. Null for a rating given without a reason; 280 characters at most.';
