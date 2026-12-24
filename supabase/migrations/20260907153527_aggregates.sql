-- Community scores.
--
-- Every screen that shows a player reads an aggregate, so it is a table kept
-- current by trigger rather than a sum computed on every read.
--
-- The trigger recomputes one appearance from scratch instead of applying a
-- delta. Delta arithmetic has to get insert, edit, delete, hide and unhide all
-- right and drifts silently the first time one of them is missed; a recompute
-- is bounded by the number of people who rated that single appearance, which
-- is bounded by the number of accounts. Correctness is worth more here than
-- the microseconds.

create table public.appearance_aggregates (
  appearance_id text not null,

  -- '' is every supporter. Any other value is that club's stand alone, which
  -- is the split the whole product is about.
  supporter_club_id text not null,

  review_count integer not null,
  score_sum numeric not null,

  -- Five 2-point bands, matching PopulationScore.bandOf in the app: a mean of
  -- 5,5 reads the same whether everyone said 5,5 or the ground split in two.
  distribution integer[] not null,

  primary key (appearance_id, supporter_club_id)
);

create index appearance_aggregates_club_idx
  on public.appearance_aggregates (supporter_club_id);

create function public.refresh_appearance_aggregate(p_appearance_id text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.appearance_aggregates where appearance_id = p_appearance_id;

  -- All supporters.
  insert into public.appearance_aggregates
    (appearance_id, supporter_club_id, review_count, score_sum, distribution)
  select p_appearance_id, '', count(*), sum(r.genel_puan),
         array[
           count(*) filter (where r.genel_puan < 3),
           count(*) filter (where r.genel_puan >= 3 and r.genel_puan < 5),
           count(*) filter (where r.genel_puan >= 5 and r.genel_puan < 7),
           count(*) filter (where r.genel_puan >= 7 and r.genel_puan < 9),
           count(*) filter (where r.genel_puan >= 9)
         ]::integer[]
    from public.reviews r
   where r.appearance_id = p_appearance_id and not r.hidden
  having count(*) > 0;

  -- One row per supporter club.
  insert into public.appearance_aggregates
    (appearance_id, supporter_club_id, review_count, score_sum, distribution)
  select p_appearance_id, r.supporter_club_id, count(*), sum(r.genel_puan),
         array[
           count(*) filter (where r.genel_puan < 3),
           count(*) filter (where r.genel_puan >= 3 and r.genel_puan < 5),
           count(*) filter (where r.genel_puan >= 5 and r.genel_puan < 7),
           count(*) filter (where r.genel_puan >= 7 and r.genel_puan < 9),
           count(*) filter (where r.genel_puan >= 9)
         ]::integer[]
    from public.reviews r
   where r.appearance_id = p_appearance_id and not r.hidden
   group by r.supporter_club_id;
end;
$$;

create function public.reviews_refresh_aggregate()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.refresh_appearance_aggregate(coalesce(new.appearance_id, old.appearance_id));
  if tg_op = 'UPDATE' and new.appearance_id is distinct from old.appearance_id then
    perform public.refresh_appearance_aggregate(old.appearance_id);
  end if;
  return null;
end;
$$;

create trigger reviews_aggregate
  after insert or update or delete on public.reviews
  for each row execute function public.reviews_refresh_aggregate();

-- Attribute scores are read far less often than the overall one — only the
-- statistics section and the radar touch them — so they stay a view until
-- they are actually hot. security_invoker keeps the reader's RLS in force
-- instead of the view owner's.
create view public.attribute_aggregates
with (security_invoker = on) as
  select r.appearance_id,
         coalesce(r.supporter_club_id, '') as supporter_club_id,
         a.key as attribute_key,
         count(*)::integer as review_count,
         sum(a.value::numeric) as score_sum
    from public.reviews r
   cross join lateral jsonb_each_text(r.attributes) a
   where not r.hidden
   group by grouping sets (
     (r.appearance_id, r.supporter_club_id, a.key),
     (r.appearance_id, a.key)
   );
