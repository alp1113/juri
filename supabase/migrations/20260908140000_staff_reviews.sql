-- Per-match coach verdicts and per-term president verdicts.
--
-- Separate tables from public.reviews for the same reason match_reviews is:
-- the keyed entity is different. A coach assignment is one club in one
-- fixture; a president term is one continuous spell in one season. Folding
-- either into appearance_id would mean a nullable column on the one key
-- every player aggregate depends on.
--
-- Football identifiers stay text with no foreign keys: the squad, fixture
-- and staff data is bundled in the app. The server holds opinions only.

create table public.coach_reviews (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  assignment_id text not null,
  match_id text not null,
  coach_id text not null,
  club_id text not null,
  supporter_club_id text not null,
  genel_puan numeric(3, 1) not null,
  attributes jsonb not null default '{}'::jsonb,
  body text,
  hidden boolean not null default false,
  created_at timestamptz not null default now(),
  edited_at timestamptz,

  constraint coach_reviews_one_per_assignment unique (user_id, assignment_id),
  constraint coach_reviews_score_range check (genel_puan >= 1 and genel_puan <= 10),
  constraint coach_reviews_score_half_step check (genel_puan * 2 = trunc(genel_puan * 2)),
  constraint coach_reviews_body_length check (body is null or char_length(body) <= 280),
  constraint coach_reviews_body_not_blank check (body is null or btrim(body) <> ''),
  constraint coach_reviews_attributes_object check (jsonb_typeof(attributes) = 'object')
);

alter table public.coach_reviews
  add constraint coach_reviews_author_profile_fkey
  foreign key (user_id) references public.profiles (id) on delete cascade;

create index coach_reviews_assignment_idx
  on public.coach_reviews (assignment_id) where not hidden;
create index coach_reviews_coach_idx
  on public.coach_reviews (coach_id) where not hidden;
create index coach_reviews_author_idx
  on public.coach_reviews (user_id, created_at desc);

comment on column public.coach_reviews.body is
  'Why the coach earned that score. Null for a verdict given without a reason.';

alter table public.coach_reviews enable row level security;

create policy coach_reviews_readable
  on public.coach_reviews for select
  to authenticated
  using (
    not hidden
    and not exists (
      select 1 from public.blocks b
       where b.user_id = (select auth.uid())
         and b.blocked_user_id = public.coach_reviews.user_id
    )
  );

create policy coach_reviews_insert_own
  on public.coach_reviews for insert
  to authenticated
  with check (
    user_id = (select auth.uid())
    and not hidden
    and supporter_club_id = (
      select p.supported_club_id from public.profiles p
       where p.id = (select auth.uid())
    )
  );

create policy coach_reviews_update_own
  on public.coach_reviews for update
  to authenticated
  using (user_id = (select auth.uid()) and not hidden)
  with check (user_id = (select auth.uid()) and not hidden);

create policy coach_reviews_delete_own
  on public.coach_reviews for delete
  to authenticated
  using (user_id = (select auth.uid()));

create function public.guard_coach_review_columns()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.user_id is distinct from old.user_id
     or new.assignment_id is distinct from old.assignment_id
     or new.match_id is distinct from old.match_id
     or new.coach_id is distinct from old.coach_id
     or new.club_id is distinct from old.club_id
     or new.supporter_club_id is distinct from old.supporter_club_id
     or new.hidden is distinct from old.hidden
     or new.created_at is distinct from old.created_at then
    raise exception 'coach_reviews: immutable column changed';
  end if;
  new.edited_at := now();
  return new;
end;
$$;

create trigger coach_reviews_guard
  before update on public.coach_reviews
  for each row
  when (current_setting('role', true) = 'authenticated')
  execute function public.guard_coach_review_columns();

-- One review per president term. Updating it replaces the previous
-- contribution; it does not create another vote.
create table public.president_reviews (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  term_id text not null,
  president_id text not null,
  club_id text not null,
  season text not null,
  supporter_club_id text not null,
  genel_puan numeric(3, 1) not null,
  attributes jsonb not null default '{}'::jsonb,
  body text,
  hidden boolean not null default false,
  created_at timestamptz not null default now(),
  edited_at timestamptz,

  constraint president_reviews_one_per_term unique (user_id, term_id),
  constraint president_reviews_score_range check (genel_puan >= 1 and genel_puan <= 10),
  constraint president_reviews_score_half_step check (genel_puan * 2 = trunc(genel_puan * 2)),
  constraint president_reviews_body_length check (body is null or char_length(body) <= 280),
  constraint president_reviews_body_not_blank check (body is null or btrim(body) <> ''),
  constraint president_reviews_attributes_object check (jsonb_typeof(attributes) = 'object')
);

alter table public.president_reviews
  add constraint president_reviews_author_profile_fkey
  foreign key (user_id) references public.profiles (id) on delete cascade;

create index president_reviews_term_idx
  on public.president_reviews (term_id) where not hidden;
create index president_reviews_president_idx
  on public.president_reviews (president_id) where not hidden;
create index president_reviews_author_idx
  on public.president_reviews (user_id, created_at desc);

comment on column public.president_reviews.body is
  'Season-linked note on the administration led by this president.';

alter table public.president_reviews enable row level security;

create policy president_reviews_readable
  on public.president_reviews for select
  to authenticated
  using (
    not hidden
    and not exists (
      select 1 from public.blocks b
       where b.user_id = (select auth.uid())
         and b.blocked_user_id = public.president_reviews.user_id
    )
  );

create policy president_reviews_insert_own
  on public.president_reviews for insert
  to authenticated
  with check (
    user_id = (select auth.uid())
    and not hidden
    and supporter_club_id = (
      select p.supported_club_id from public.profiles p
       where p.id = (select auth.uid())
    )
  );

create policy president_reviews_update_own
  on public.president_reviews for update
  to authenticated
  using (user_id = (select auth.uid()) and not hidden)
  with check (user_id = (select auth.uid()) and not hidden);

create policy president_reviews_delete_own
  on public.president_reviews for delete
  to authenticated
  using (user_id = (select auth.uid()));

create function public.guard_president_review_columns()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.user_id is distinct from old.user_id
     or new.term_id is distinct from old.term_id
     or new.president_id is distinct from old.president_id
     or new.club_id is distinct from old.club_id
     or new.season is distinct from old.season
     or new.supporter_club_id is distinct from old.supporter_club_id
     or new.hidden is distinct from old.hidden
     or new.created_at is distinct from old.created_at then
    raise exception 'president_reviews: immutable column changed';
  end if;
  new.edited_at := now();
  return new;
end;
$$;

create trigger president_reviews_guard
  before update on public.president_reviews
  for each row
  when (current_setting('role', true) = 'authenticated')
  execute function public.guard_president_review_columns();
