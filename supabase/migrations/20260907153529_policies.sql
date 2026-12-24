-- Row level security.
--
-- The anon key ships inside the app binary, so it is public by construction.
-- Everything below is the actual security boundary; nothing may depend on the
-- client choosing to behave.

alter table public.profiles enable row level security;
alter table public.reviews enable row level security;
alter table public.take_likes enable row level security;
alter table public.poll_votes enable row level security;
alter table public.reports enable row level security;
alter table public.blocks enable row level security;
alter table public.appearance_aggregates enable row level security;

-- Profiles are the public face of a supporter: a username and a badge.
create policy profiles_readable
  on public.profiles for select
  to authenticated
  using (true);

create policy profiles_update_own
  on public.profiles for update
  to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- No insert policy: profiles are created only by the signup trigger, and no
-- delete policy: an account is removed through auth, which cascades.

-- A take is visible unless it was hidden by moderation or its author has been
-- blocked by whoever is reading.
create policy reviews_readable
  on public.reviews for select
  to authenticated
  using (
    not hidden
    and not exists (
      select 1 from public.blocks b
       where b.user_id = (select auth.uid())
         and b.blocked_user_id = public.reviews.user_id
    )
  );

-- Authorship, the supporter snapshot and the like count are all server-side
-- facts. A client may not claim somebody else's name, backdate a take, award
-- itself likes, or unhide something moderation hid.
create policy reviews_insert_own
  on public.reviews for insert
  to authenticated
  with check (
    user_id = (select auth.uid())
    and like_count = 0
    and not hidden
    and supporter_club_id = (
      select p.supported_club_id from public.profiles p
       where p.id = (select auth.uid())
    )
  );

create policy reviews_update_own
  on public.reviews for update
  to authenticated
  using (user_id = (select auth.uid()) and not hidden)
  with check (user_id = (select auth.uid()) and not hidden);

create policy reviews_delete_own
  on public.reviews for delete
  to authenticated
  using (user_id = (select auth.uid()));

-- Columns a client must never move, even on its own row. update policies
-- cannot pin individual columns, so a trigger does it.
create function public.guard_review_columns()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.like_count is distinct from old.like_count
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

-- Runs for clients only. Moderation and the like-count trigger both write as
-- the table owner, which this check deliberately does not constrain.
create trigger reviews_guard
  before update on public.reviews
  for each row
  when (current_setting('role', true) = 'authenticated')
  execute function public.guard_review_columns();

create policy likes_readable
  on public.take_likes for select to authenticated using (true);

create policy likes_insert_own
  on public.take_likes for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy likes_delete_own
  on public.take_likes for delete to authenticated
  using (user_id = (select auth.uid()));

create policy votes_readable
  on public.poll_votes for select to authenticated using (true);

create policy votes_write_own
  on public.poll_votes for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy votes_update_own
  on public.poll_votes for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- A report is between the reporter and moderation; nobody else reads it, and
-- nobody edits one after the fact.
create policy reports_insert_own
  on public.reports for insert to authenticated
  with check (reporter_id = (select auth.uid()));

create policy reports_read_own
  on public.reports for select to authenticated
  using (reporter_id = (select auth.uid()));

create policy blocks_own
  on public.blocks for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- Aggregates are the published community score: readable by anyone signed in,
-- writable only by the trigger that owns them.
create policy aggregates_readable
  on public.appearance_aggregates for select to authenticated using (true);
