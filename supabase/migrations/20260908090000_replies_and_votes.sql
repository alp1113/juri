-- Replies, and turning a like into a vote.
--
-- Two changes that belong together because they share a shape: a take can now
-- be answered, and both a take and an answer can be pushed up or down.
--
-- Likes were a membership table — a row meant "this person liked this". A vote
-- needs a direction, so the row gains a value and the table gains an honest
-- name. Existing rows are all likes, which is exactly what the default says.

alter table public.take_likes rename to take_votes;
alter index take_likes_user_idx rename to take_votes_user_idx;

alter table public.take_votes
  add column value smallint not null default 1
    constraint take_votes_direction check (value in (-1, 1));

alter table public.reviews
  add column dislike_count integer not null default 0;

-- like_count and dislike_count are caches of take_votes, recomputed from
-- scratch for the one review that moved. Same reasoning as the appearance
-- aggregates: delta arithmetic has to get insert, flip and delete all right,
-- and drifts silently the first time one of them is missed.
--
-- The set_config pair is not optional: guard_review_columns aborts any
-- authenticated update that moves a count, and SECURITY DEFINER does not
-- change the `role` PostgREST puts on the transaction. Dropping it is how
-- liking a take broke the first time (see 20260907154234_guard_fix.sql).
create or replace function public.sync_like_count()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_review uuid := coalesce(new.review_id, old.review_id);
begin
  perform set_config('juri.internal_write', 'on', true);
  update public.reviews
     set like_count = (
           select count(*) from public.take_votes
            where review_id = v_review and value = 1
         ),
         dislike_count = (
           select count(*) from public.take_votes
            where review_id = v_review and value = -1
         )
   where id = v_review;
  perform set_config('juri.internal_write', 'off', true);
  return null;
end;
$$;

-- The guard has two new columns to protect, and they are server-side facts
-- for the same reason like_count is.
create or replace function public.guard_review_columns()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  -- Our own triggers are not clients.
  if coalesce(current_setting('juri.internal_write', true), 'off') = 'on' then
    return new;
  end if;

  if new.like_count is distinct from old.like_count
     or new.dislike_count is distinct from old.dislike_count
     or new.reply_count is distinct from old.reply_count
     or new.hidden is distinct from old.hidden
     or new.user_id is distinct from old.user_id
     or new.supporter_club_id is distinct from old.supporter_club_id
     or new.appearance_id is distinct from old.appearance_id
     or new.created_at is distinct from old.created_at then
    raise exception 'reviews: immutable column changed';
  end if;

  new.edited_at := now();
  return new;
end;
$$;

-- Flipping a vote is an update, which the old trigger never had to handle.
drop trigger take_likes_count on public.take_votes;
create trigger take_votes_count
  after insert or update or delete on public.take_votes
  for each row execute function public.sync_like_count();

-- A reply hangs off a take, and optionally off another reply. parent_id is
-- the whole thread structure; depth is a cache of how far down it sits so a
-- client can indent without walking the chain on every row.
create table public.replies (
  id uuid primary key default gen_random_uuid(),
  review_id uuid not null references public.reviews (id) on delete cascade,
  parent_id uuid references public.replies (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,

  -- The badge shown beside the name, snapshotted the way reviews do it: a
  -- reply written as a Galatasaray supporter keeps that colour after a
  -- transfer of allegiance.
  supporter_club_id text not null,

  body text not null,
  created_at timestamptz not null default now(),
  edited_at timestamptz,
  hidden boolean not null default false,
  like_count integer not null default 0,
  dislike_count integer not null default 0,
  depth integer not null default 0,

  constraint replies_body_length check (char_length(body) between 1 and 500),

  -- Threads nest, but not without end: past this the indentation is unusable
  -- on a phone and the only thing being nested is an argument between two
  -- people who should be replying at the top level.
  constraint replies_depth_bound check (depth between 0 and 12)
);

-- Same reason as reviews_author_profile_fkey: PostgREST cannot reach profiles
-- through auth.users, so a reply would arrive without the name that gives it a
-- voice. Naming profiles as the author gives the embed a path.
alter table public.replies
  add constraint replies_author_profile_fkey
  foreign key (user_id) references public.profiles (id) on delete cascade;

create index replies_review_idx on public.replies (review_id, created_at);
create index replies_parent_idx on public.replies (parent_id);
create index replies_user_idx on public.replies (user_id);

-- depth and review_id are derived from the parent, never from the client: a
-- reply must not be able to claim a different thread than the one it hangs in.
create function public.replies_place_in_thread()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_parent_review uuid;
  v_parent_depth integer;
begin
  if new.parent_id is null then
    new.depth := 0;
    return new;
  end if;

  select review_id, depth into v_parent_review, v_parent_depth
    from public.replies where id = new.parent_id;

  if v_parent_review is null then
    raise exception 'parent reply % does not exist', new.parent_id;
  end if;

  new.review_id := v_parent_review;
  new.depth := v_parent_depth + 1;
  return new;
end;
$$;

create trigger replies_place
  before insert on public.replies
  for each row execute function public.replies_place_in_thread();

create table public.reply_votes (
  reply_id uuid not null references public.replies (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  value smallint not null
    constraint reply_votes_direction check (value in (-1, 1)),
  created_at timestamptz not null default now(),
  primary key (reply_id, user_id)
);

create index reply_votes_user_idx on public.reply_votes (user_id);

create function public.sync_reply_vote_counts()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reply uuid := coalesce(new.reply_id, old.reply_id);
begin
  perform set_config('juri.internal_write', 'on', true);
  update public.replies
     set like_count = (
           select count(*) from public.reply_votes
            where reply_id = v_reply and value = 1
         ),
         dislike_count = (
           select count(*) from public.reply_votes
            where reply_id = v_reply and value = -1
         )
   where id = v_reply;
  perform set_config('juri.internal_write', 'off', true);
  return null;
end;
$$;

create trigger reply_votes_count
  after insert or update or delete on public.reply_votes
  for each row execute function public.sync_reply_vote_counts();

-- The count columns are server-side facts, the same way they are on reviews.
create function public.guard_reply_columns()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  -- Our own count triggers are not clients.
  if coalesce(current_setting('juri.internal_write', true), 'off') = 'on' then
    return new;
  end if;

  if new.user_id is distinct from old.user_id
     or new.review_id is distinct from old.review_id
     or new.parent_id is distinct from old.parent_id
     or new.depth is distinct from old.depth
     or new.created_at is distinct from old.created_at
     or new.supporter_club_id is distinct from old.supporter_club_id
     or new.like_count is distinct from old.like_count
     or new.dislike_count is distinct from old.dislike_count then
    raise exception 'replies: immutable column changed';
  end if;

  new.edited_at := now();
  return new;
end;
$$;

-- Runs for clients only, the way reviews_guard does: moderation and the count
-- triggers both write as the table owner.
create trigger replies_guard
  before update on public.replies
  for each row
  when (current_setting('role', true) = 'authenticated')
  execute function public.guard_reply_columns();

alter table public.replies enable row level security;
alter table public.reply_votes enable row level security;

-- Same visibility rule as a take: hidden by moderation, or written by someone
-- this reader has blocked, means it is not there.
create policy replies_readable
  on public.replies for select
  to authenticated
  using (
    not hidden
    and not exists (
      select 1 from public.blocks b
       where b.user_id = (select auth.uid())
         and b.blocked_user_id = public.replies.user_id
    )
  );

create policy replies_insert_own
  on public.replies for insert
  to authenticated
  with check (
    user_id = (select auth.uid())
    and like_count = 0
    and dislike_count = 0
    and not hidden
    and supporter_club_id = (
      select p.supported_club_id from public.profiles p
       where p.id = (select auth.uid())
    )
  );

create policy replies_update_own
  on public.replies for update
  to authenticated
  using (user_id = (select auth.uid()) and not hidden)
  with check (user_id = (select auth.uid()) and not hidden);

create policy replies_delete_own
  on public.replies for delete
  to authenticated
  using (user_id = (select auth.uid()));

create policy reply_votes_readable
  on public.reply_votes for select to authenticated using (true);

create policy reply_votes_insert_own
  on public.reply_votes for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy reply_votes_update_own
  on public.reply_votes for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy reply_votes_delete_own
  on public.reply_votes for delete to authenticated
  using (user_id = (select auth.uid()));

-- Flipping a like to a dislike is an update, which the like-only table never
-- allowed. Without this a vote could only be removed and re-cast, which loses
-- the row between two round trips.
create policy take_votes_update_own
  on public.take_votes for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- A reply count per take, so a card can say "4 yanıt" without fetching the
-- thread. A column kept current by trigger, the way like_count is: the feed
-- reads it on every row, and a view would mean a grouped scan per page.
alter table public.reviews
  add column reply_count integer not null default 0;

create function public.sync_reply_count()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_review uuid := coalesce(new.review_id, old.review_id);
begin
  perform set_config('juri.internal_write', 'on', true);
  update public.reviews
     set reply_count = (
       select count(*) from public.replies
        where review_id = v_review and not hidden
     )
   where id = v_review;
  perform set_config('juri.internal_write', 'off', true);
  return null;
end;
$$;

-- Hiding a reply has to move the number too, which makes this an update
-- trigger as well as insert and delete — but only for `hidden`, or every vote
-- on a reply would pointlessly rewrite the review row as well.
create trigger replies_count
  after insert or delete or update of hidden on public.replies
  for each row execute function public.sync_reply_count();
