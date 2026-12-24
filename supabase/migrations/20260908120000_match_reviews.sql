-- Verdicts on whole fixtures.
--
-- A separate table from public.reviews rather than a review of a synthetic
-- "match appearance". The two answer different questions: one is about how a
-- player played, this one is about whether the ninety minutes were worth
-- watching. They also have different keys — one verdict per person per match,
-- not per appearance — and folding them together would mean a nullable
-- appearance_id on the one column every policy and aggregate depends on.
--
-- The football identifiers stay text with no foreign keys, for the same reason
-- reviews does it: the squad and fixture data is bundled in the app, and the
-- server holds opinions only.

create table public.match_reviews (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  match_id text not null,

  -- The author's supporter identity at the moment of writing, snapshotted the
  -- way a take's is: a verdict written from the away end keeps that badge.
  supporter_club_id text not null,

  score numeric(3, 1) not null,
  body text,

  -- Set by moderation, never by the author.
  hidden boolean not null default false,
  created_at timestamptz not null default now(),
  edited_at timestamptz,

  constraint match_reviews_one_per_match unique (user_id, match_id),
  constraint match_reviews_score_range check (score >= 1 and score <= 10),
  constraint match_reviews_score_half_step check (score * 2 = trunc(score * 2)),
  constraint match_reviews_body_length check (body is null or char_length(body) <= 280),
  constraint match_reviews_body_not_blank check (body is null or btrim(body) <> '')
);

-- Same reasoning as reviews_author_profile_fkey: PostgREST cannot reach
-- profiles through auth.users, so a verdict would arrive without the name
-- that gives it a voice.
alter table public.match_reviews
  add constraint match_reviews_author_profile_fkey
  foreign key (user_id) references public.profiles (id) on delete cascade;

create index match_reviews_match_idx on public.match_reviews (match_id) where not hidden;
create index match_reviews_author_idx on public.match_reviews (user_id, created_at desc);

comment on column public.match_reviews.body is
  'Why the match earned that score. Null for a verdict given without a reason.';

alter table public.match_reviews enable row level security;

create policy match_reviews_readable
  on public.match_reviews for select
  to authenticated
  using (
    not hidden
    and not exists (
      select 1 from public.blocks b
       where b.user_id = (select auth.uid())
         and b.blocked_user_id = public.match_reviews.user_id
    )
  );

create policy match_reviews_insert_own
  on public.match_reviews for insert
  to authenticated
  with check (
    user_id = (select auth.uid())
    and not hidden
    and supporter_club_id = (
      select p.supported_club_id from public.profiles p
       where p.id = (select auth.uid())
    )
  );

create policy match_reviews_update_own
  on public.match_reviews for update
  to authenticated
  using (user_id = (select auth.uid()) and not hidden)
  with check (user_id = (select auth.uid()) and not hidden);

create policy match_reviews_delete_own
  on public.match_reviews for delete
  to authenticated
  using (user_id = (select auth.uid()));

-- Columns a client must never move, even on its own row. Same trigger shape as
-- guard_review_columns, and here for the same reason: an update policy cannot
-- pin individual columns.
create function public.guard_match_review_columns()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.user_id is distinct from old.user_id
     or new.match_id is distinct from old.match_id
     or new.supporter_club_id is distinct from old.supporter_club_id
     or new.hidden is distinct from old.hidden
     or new.created_at is distinct from old.created_at then
    raise exception 'match_reviews: immutable column changed';
  end if;

  new.edited_at := now();
  return new;
end;
$$;

create trigger match_reviews_guard
  before update on public.match_reviews
  for each row
  when (current_setting('role', true) = 'authenticated')
  execute function public.guard_match_review_columns();

-- The published verdict on a fixture, kept current by trigger for the same
-- reason appearance_aggregates is: every match screen reads it, and the
-- Sıralama tab reads all of them at once. Recomputed from scratch per match
-- rather than by delta — see 20260907153527_aggregates.sql.
create table public.match_aggregates (
  match_id text not null,

  -- '' is every supporter. Any other value is that stand on its own, which is
  -- the split this product exists to show.
  supporter_club_id text not null,

  review_count integer not null,
  score_sum numeric not null,
  distribution integer[] not null,

  primary key (match_id, supporter_club_id)
);

create index match_aggregates_club_idx
  on public.match_aggregates (supporter_club_id);

create function public.refresh_match_aggregate(p_match_id text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.match_aggregates where match_id = p_match_id;

  insert into public.match_aggregates
    (match_id, supporter_club_id, review_count, score_sum, distribution)
  select p_match_id, '', count(*), sum(m.score),
         array[
           count(*) filter (where m.score < 3),
           count(*) filter (where m.score >= 3 and m.score < 5),
           count(*) filter (where m.score >= 5 and m.score < 7),
           count(*) filter (where m.score >= 7 and m.score < 9),
           count(*) filter (where m.score >= 9)
         ]::integer[]
    from public.match_reviews m
   where m.match_id = p_match_id and not m.hidden
  having count(*) > 0;

  insert into public.match_aggregates
    (match_id, supporter_club_id, review_count, score_sum, distribution)
  select p_match_id, m.supporter_club_id, count(*), sum(m.score),
         array[
           count(*) filter (where m.score < 3),
           count(*) filter (where m.score >= 3 and m.score < 5),
           count(*) filter (where m.score >= 5 and m.score < 7),
           count(*) filter (where m.score >= 7 and m.score < 9),
           count(*) filter (where m.score >= 9)
         ]::integer[]
    from public.match_reviews m
   where m.match_id = p_match_id and not m.hidden
   group by m.supporter_club_id;
end;
$$;

create function public.match_reviews_refresh_aggregate()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.refresh_match_aggregate(coalesce(new.match_id, old.match_id));
  return null;
end;
$$;

create trigger match_reviews_aggregate
  after insert or update or delete on public.match_reviews
  for each row execute function public.match_reviews_refresh_aggregate();

alter table public.match_aggregates enable row level security;

create policy match_aggregates_readable
  on public.match_aggregates for select to authenticated using (true);
