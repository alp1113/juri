-- Community scores, totalled on the server.
--
-- Phones used to download every rating to work these out. Now they read one
-- row per rated subject and population, so a launch costs what the football
-- costs, not what the crowd costs, and later reads fetch only what moved.
--
-- subject_id is an appearance, match, coach assignment or president term.
-- population '' is everybody; otherwise it is one club's supporters. Matches
-- keep every stand; the rest keep only the stand of the club being judged,
-- because that is the only split the app shows for them.
create table public.community_scores (
  id bigint generated always as identity unique,
  kind text not null check (kind in ('appearance','match','coach','president')),
  subject_id text not null,
  population text not null,
  review_count integer not null,
  score_sum numeric not null,
  -- Five 2-point bands, matching PopulationScore.bandOf in the app.
  distribution integer[] not null,
  -- {"pas": [count, sum]}
  attributes jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default clock_timestamp(),
  primary key (kind, subject_id, population)
);
create index community_scores_updated on public.community_scores (updated_at);
alter table public.community_scores enable row level security;
revoke all on public.community_scores from anon, authenticated;
grant select on public.community_scores to anon, authenticated;
create policy community_scores_read on public.community_scores
  for select to anon, authenticated using (true);

-- Internal: the four kinds of rating in one shape.
create view public.all_ratings with (security_invoker = on) as
  select 'appearance'::text as kind, appearance_id as subject_id, supporter_club_id,
         club_id as own_club, genel_puan as score, attributes from public.reviews where not hidden
  union all
  select 'match', match_id, supporter_club_id, null, score, '{}'::jsonb
    from public.match_reviews where not hidden
  union all
  select 'coach', assignment_id, supporter_club_id, club_id, genel_puan, attributes
    from public.coach_reviews where not hidden
  union all
  select 'president', term_id, supporter_club_id, club_id, genel_puan, attributes
    from public.president_reviews where not hidden;
revoke all on public.all_ratings from anon, authenticated;

-- Recomputed from scratch per subject: a delta has to get insert, edit,
-- delete, hide and unhide all right, and drifts silently when one is missed.
create function public.refresh_community_score(p_kind text, p_subject text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  -- Two people rating the same thing at once would each miss the other's
  -- uncommitted row. Take turns; the next statement sees what the last wrote.
  perform pg_advisory_xact_lock(hashtextextended(p_kind || '/' || p_subject, 0));

  -- An emptied population is zeroed, not deleted, or phones that ask only for
  -- what changed would never hear about it.
  update public.community_scores c
     set review_count = 0, score_sum = 0, distribution = '{0,0,0,0,0}',
         attributes = '{}', updated_at = clock_timestamp()
   where c.kind = p_kind and c.subject_id = p_subject and c.review_count > 0
     and not exists (
       select 1 from public.all_ratings r
        where r.kind = p_kind and r.subject_id = p_subject
          and (c.population = '' or (r.supporter_club_id = c.population
               and (r.own_club is null or r.own_club = c.population))));

  with rated as materialized (
    select * from public.all_ratings r where r.kind = p_kind and r.subject_id = p_subject
  ), counted as (
    select '' as population, score, attributes from rated
    union all
    select supporter_club_id, score, attributes from rated
     where own_club is null or own_club = supporter_club_id
  ), attribute_totals as (
    select t.population, jsonb_object_agg(t.key, jsonb_build_array(t.n, t.total)) as attributes
      from (
        select c.population, a.key, count(*) as n, sum((a.value #>> '{}')::numeric) as total
          from counted c cross join lateral jsonb_each(c.attributes) a
         -- Rows from before attributes were checked may hold anything.
         where case when jsonb_typeof(a.value) = 'number'
                    then (a.value #>> '{}')::numeric between 1 and 10 else false end
         group by c.population, a.key
      ) t group by t.population
  )
  insert into public.community_scores as held
    (kind, subject_id, population, review_count, score_sum, distribution, attributes)
  select p_kind, p_subject, c.population, count(*), sum(c.score),
         array[
           count(*) filter (where c.score < 3),
           count(*) filter (where c.score >= 3 and c.score < 5),
           count(*) filter (where c.score >= 5 and c.score < 7),
           count(*) filter (where c.score >= 7 and c.score < 9),
           count(*) filter (where c.score >= 9)
         ]::integer[],
         coalesce((select a.attributes from attribute_totals a where a.population = c.population), '{}')
    from counted c group by c.population
  on conflict (kind, subject_id, population) do update
    set review_count = excluded.review_count, score_sum = excluded.score_sum,
        distribution = excluded.distribution, attributes = excluded.attributes,
        updated_at = clock_timestamp();
end;
$$;
revoke all on function public.refresh_community_score(text, text) from public, anon, authenticated;

-- One trigger function for all four tables: the kind and the name of its
-- subject column arrive as arguments. Subjects are immutable on update.
create function public.rating_changed() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform public.refresh_community_score(
    tg_argv[0], to_jsonb(coalesce(new, old)) ->> tg_argv[1]);
  return null;
end;
$$;
revoke all on function public.rating_changed() from public, anon, authenticated;

-- The totals nothing read. They also recomputed by delete-then-insert, so two
-- simultaneous ratings of one match could make one of them fail.
drop trigger reviews_aggregate on public.reviews;
drop trigger match_reviews_aggregate on public.match_reviews;
drop function public.reviews_refresh_aggregate();
drop function public.match_reviews_refresh_aggregate();
drop function public.refresh_appearance_aggregate(text);
drop function public.refresh_match_aggregate(text);
drop view public.attribute_aggregates;
drop table public.appearance_aggregates;
drop table public.match_aggregates;

-- "update of" the rating columns only: a vote or a reply count on a review
-- must not recompute the score.
create trigger community_score after insert or delete or update of genel_puan, attributes, hidden
  on public.reviews for each row execute function public.rating_changed('appearance', 'appearance_id');
create trigger community_score after insert or delete or update of score, hidden
  on public.match_reviews for each row execute function public.rating_changed('match', 'match_id');
create trigger community_score after insert or delete or update of genel_puan, attributes, hidden
  on public.coach_reviews for each row execute function public.rating_changed('coach', 'assignment_id');
create trigger community_score after insert or delete or update of genel_puan, attributes, hidden
  on public.president_reviews for each row execute function public.rating_changed('president', 'term_id');

-- Everything rated so far.
do $$ declare s record; begin
  for s in select distinct kind, subject_id from public.all_ratings loop
    perform public.refresh_community_score(s.kind, s.subject_id);
  end loop;
end $$;

-- What a screen asks for when it opens: the newest written notes on one thing.
create index coach_reviews_notes on public.coach_reviews (coach_id, created_at desc) where body is not null and not hidden;
create index president_reviews_notes on public.president_reviews (president_id, created_at desc) where body is not null and not hidden;
create index match_reviews_notes on public.match_reviews (created_at desc) where body is not null and not hidden;
