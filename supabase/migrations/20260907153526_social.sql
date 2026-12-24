-- Likes, votes, and the two things a user-generated-content app cannot ship
-- without: a way to report a take and a way to never see somebody again.

create table public.take_likes (
  review_id uuid not null references public.reviews (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (review_id, user_id)
);

create index take_likes_user_idx on public.take_likes (user_id);

-- like_count on the review is a cache of this table. Maintained here so a
-- client can never write a number nobody earned.
create function public.sync_like_count()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_review uuid := coalesce(new.review_id, old.review_id);
begin
  update public.reviews
     set like_count = (
       select count(*) from public.take_likes where review_id = v_review
     )
   where id = v_review;
  return null;
end;
$$;

create trigger take_likes_count
  after insert or delete on public.take_likes
  for each row execute function public.sync_like_count();

create table public.poll_votes (
  match_id text not null,
  user_id uuid not null references auth.users (id) on delete cascade,
  player_id text not null,
  created_at timestamptz not null default now(),
  primary key (match_id, user_id)
);

-- One vote per person per match, changeable. The tally is a view rather than
-- a column: nothing here should ever be able to show a count nobody cast.
create view public.poll_tallies
with (security_invoker = on) as
  select match_id, player_id, count(*)::integer as votes
    from public.poll_votes
   group by match_id, player_id;

create table public.reports (
  id uuid primary key default gen_random_uuid(),
  review_id uuid not null references public.reviews (id) on delete cascade,
  reporter_id uuid not null references auth.users (id) on delete cascade,
  reason text not null,
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  constraint reports_once unique (review_id, reporter_id),
  constraint reports_reason_length check (char_length(reason) between 1 and 500)
);

create index reports_open_idx on public.reports (created_at desc) where resolved_at is null;

create table public.blocks (
  user_id uuid not null references auth.users (id) on delete cascade,
  blocked_user_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, blocked_user_id),
  constraint blocks_not_self check (user_id <> blocked_user_id)
);
