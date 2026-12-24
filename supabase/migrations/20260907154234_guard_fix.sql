-- The immutable-column guard was firing on our own like-count trigger.
--
-- sync_like_count updates reviews.like_count, and although it is SECURITY
-- DEFINER, that changes the acting *user* and not the `role` setting PostgREST
-- puts on the transaction. So the guard saw an ordinary authenticated update,
-- found like_count moving, and aborted the whole statement — liking a take
-- failed with "immutable column changed" and no like was ever stored.
--
-- The fix is an explicit, transaction-local flag that only our own trigger
-- sets. SET LOCAL dies with the transaction and PostgREST gives a request no
-- way to set a GUC of its own, so a client cannot reach it.
--
-- Only the two functions change. Replacing the trigger itself would need an
-- ACCESS EXCLUSIVE lock on reviews, and its existing WHEN clause already keeps
-- the guard off service_role writes, so there is nothing to gain by touching it.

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
       select count(*) from public.take_likes where review_id = v_review
     )
   where id = v_review;
  perform set_config('juri.internal_write', 'off', true);
  return null;
end;
$$;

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

-- Recomputing an aggregate is our business, not a client's. It only ever
-- rewrites a row from the reviews that already exist, so exposing it risked
-- nothing but our CPU — and there is no reason to expose it.
revoke all on function public.refresh_appearance_aggregate(text) from public, anon, authenticated;
